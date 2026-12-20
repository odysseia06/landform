//! A runtime rating field for the river network. One minimax search finds
//! the rise needed to reach each bank cell, including intervening ridges.
//! No water is retained between queries. The caller supplies the stage.

use super::catchments::Confluence;
use super::{CourseIndex, FLOW_REACH_M, FLOW_SPEED_MAX, FLOW_SPEED_MIN};
use crate::{Grid, LandformError, Water};
use std::cmp::Reverse;
use std::collections::{BinaryHeap, HashMap};

#[derive(Debug, Clone, Copy)]
pub struct StageCell {
    /// Depth at the highest stage, including any permanent water.
    pub peak_m: f32,
    /// Waterline increase that must be exceeded to connect to the river.
    pub sill_m: f32,
    /// Velocity XZ at the highest stage, in metres per second.
    pub velocity: [f32; 2],
    /// Speed coefficient and reciprocal peak speed, before near-shore fades.
    pub rating: [f32; 2],
    /// Index in Water::rivers. Still water has no course.
    pub course: Option<usize>,
    pub junction: Confluence,
    pub(super) base_m: f32,
}

pub struct RiverStage {
    pub(super) size: usize,
    pub(super) cell_m: f32,
    pub(super) course_count: usize,
    pub(super) limit_m: f32,
    pub(super) cells: HashMap<usize, StageCell>,
}

impl RiverStage {
    /// Precompute the wet network and the lowest connected spill paths.
    /// Grid coordinates use the same origin and scale as water_surface.
    pub fn new(heights: &Grid<f32>, depth: &Grid<f32>, water: &Water, limit_m: f32) -> Result<Self, LandformError> {
        let size = heights.width;
        if size == 0
            || heights.height != size
            || depth.width != size
            || depth.height != size
            || size.checked_mul(size) != Some(heights.data.len())
            || depth.data.len() != heights.data.len()
            || !limit_m.is_finite()
            || limit_m <= 0.0
            || !heights.cell_size.is_finite()
            || heights.cell_size <= 0.0
            || heights.cell_size != depth.cell_size
        {
            return Err(LandformError::BadConfig(
                "river stage needs equal square grids and a positive finite rise".into(),
            ));
        }
        let mut cells = HashMap::new();
        let courses = CourseIndex::new(water);
        let mut open = BinaryHeap::new();
        let spacing = f64::from(heights.cell_size);
        let centre = (size / 2) as f64;
        let position = |k: usize| (((k % size) as f64 - centre) * spacing, ((k / size) as f64 - centre) * spacing);
        for (k, &base_m) in depth.data.iter().enumerate() {
            if !base_m.is_finite() || !heights.data[k].is_finite() {
                return Err(LandformError::BadConfig("river stage requires finite surface inputs".into()));
            }
            if base_m <= 0.0 {
                continue;
            }
            let at = position(k);
            let channel = courses.place_of(at).filter(|place| {
                // Do not raise a still lake beside a channel or past its mouth.
                let surface = heights.data[k] + base_m;
                let line = &courses.lines[place.course];
                let (a, b) = line.ends(place.stretch);
                let distance = line.along_m[a] + place.share * (line.along_m[b] - line.along_m[a]);
                let near_end = line.along_m.last().copied().unwrap_or_default() - distance <= FLOW_REACH_M;
                let lake_end = match line.course.end {
                    crate::CourseEnd::Lake(id) if near_end => Some(id),
                    _ => None,
                };
                let lake = line
                    .course
                    .from_lake
                    .filter(|_| distance <= FLOW_REACH_M)
                    .into_iter()
                    .chain(lake_end)
                    .filter_map(|id| water.lakes.get(id))
                    .any(|lake| (surface - lake.level_m).abs() < 0.001);
                place.beyond_m <= spacing && !lake
            });
            let mut cell = StageCell {
                peak_m: base_m,
                base_m,
                velocity: [0.0; 2],
                rating: [0.0; 2],
                course: channel.map(|place| place.course),
                junction: Confluence::default(),
                sill_m: 0.0,
            };
            if let Some(place) = channel {
                cell.sill_m = -base_m;
                cell.junction = Confluence::at(&courses.lines[place.course], place);
                cell.peak_m += limit_m;
                let (flow, rating) = courses.flow_profile(place, f64::from(cell.peak_m));
                cell.velocity = flow.velocity().map(|v| v as f32);
                cell.rating = rating;
                open.push(Reverse((0_u32, k)));
            }
            cells.insert(k, cell);
        }
        // Positive float bit patterns sort by value. The cell index breaks ties
        // deterministically, independent of hash table iteration order.
        while let Some(Reverse((cost, k))) = open.pop() {
            if cells[&k].sill_m.max(0.0).to_bits() != cost {
                continue;
            }
            let i = k % size;
            let j = k / size;
            let neighbours = [
                (i > 0).then(|| k - 1),
                (i + 1 < size).then_some(k + 1),
                (j > 0).then(|| k - size),
                (j + 1 < size).then_some(k + size),
            ];
            for n in neighbours.into_iter().flatten() {
                if depth.data[n] > 0.0 || cells.get(&n).is_some_and(|c| c.sill_m.to_bits() <= cost) {
                    continue;
                }
                let at = position(n);
                let Some(place) = courses.place_of(at) else { continue };
                if place.beyond_m >= FLOW_REACH_M {
                    continue;
                }
                let line = &courses.lines[place.course];
                let (a, b) = line.ends(place.stretch);
                let points = &line.course.points;
                let surface = points[a].surface_m + place.share as f32 * (points[b].surface_m - points[a].surface_m);
                let base_m = surface - heights.data[n];
                let sill_m = f32::from_bits(cost).max(-base_m);
                if sill_m >= limit_m || cells.get(&n).is_some_and(|c| c.sill_m <= sill_m) {
                    continue;
                }
                let peak_m = base_m + limit_m;
                let (flow, rating) = courses.flow_profile(place, f64::from(peak_m));
                cells.insert(
                    n,
                    StageCell {
                        peak_m,
                        base_m,
                        sill_m,
                        junction: Confluence::at(line, place),
                        course: Some(place.course),
                        velocity: flow.velocity().map(|v| v as f32),
                        rating,
                    },
                );
                open.push(Reverse((sill_m.to_bits(), n)));
            }
        }
        Ok(Self {
            size,
            cell_m: heights.cell_size,
            course_count: water.rivers.len(),
            limit_m,
            cells,
        })
    }

    pub fn cell(&self, x: usize, z: usize) -> Option<&StageCell> {
        if x >= self.size || z >= self.size {
            return None;
        }
        self.cells.get(&(z * self.size + x))
    }

    /// Depth and horizontal velocity at a given rise above normal water.
    /// The unchanged bed depth takes precedence at zero rise.
    pub fn sample(&self, x: usize, z: usize, rise_m: f32) -> (f32, [f32; 2]) {
        let Some(cell) = self.cell(x, z) else { return (0.0, [0.0; 2]) };
        let rise = if rise_m.is_finite() { rise_m.clamp(0.0, self.limit_m) } else { 0.0 };
        self.sample_column(cell, rise)
    }

    pub(super) fn sample_column(&self, cell: &StageCell, rise: f32) -> (f32, [f32; 2]) {
        if cell.course.is_none() {
            return (cell.base_m, [0.0; 2]);
        }
        if cell.sill_m >= rise {
            return (0.0, [0.0; 2]);
        }
        let depth = (cell.base_m + rise).max(0.0);
        let [coefficient, inverse_peak] = cell.rating;
        let scale = (depth.powf(2.0 / 3.0) * coefficient).clamp(FLOW_SPEED_MIN as f32, FLOW_SPEED_MAX as f32) * inverse_peak;
        (depth, cell.velocity.map(|v| v * scale))
    }

    /// Fill a copy of the original depth grid for a single maximum-extent mesh.
    pub fn peak_grid(&self, cell_size: f32) -> Grid<f32> {
        let mut data = vec![0.0; self.size * self.size];
        for (&index, cell) in &self.cells {
            data[index] = cell.peak_m;
        }
        Grid {
            width: self.size,
            height: self.size,
            cell_size,
            data,
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use crate::{CourseEnd, CoursePoint, RiverCourse};

    fn valley() -> (Grid<f32>, Grid<f32>, Water) {
        let mut bed = Grid {
            width: 11,
            height: 11,
            cell_size: 1.0,
            data: vec![15.0; 121],
        };
        let mut depth = Grid {
            data: vec![0.0; 121],
            ..bed.clone()
        };
        for x in 0..11 {
            bed.data[55 + x] = 9.5 + (5.0 - x as f32) * 0.02;
            depth.data[55 + x] = 0.5;
        }
        let points = (-5..=5)
            .map(|x| CoursePoint {
                x_m: x as f32,
                z_m: 0.0,
                surface_m: 10.0 - x as f32 * 0.02,
                width_m: 1.5,
                depth_m: 0.5,
            })
            .collect();
        let river = RiverCourse {
            drawn: Some(0),
            from_lake: None,
            end: CourseEnd::Edge,
            points,
        };
        (
            bed,
            depth,
            Water {
                rivers: vec![river],
                lakes: vec![],
            },
        )
    }

    #[test]
    fn connected_banks_wait_for_the_lowest_pass_and_drain_again() {
        let (mut bed, depth, water) = valley();
        bed.data[71] = 10.75;
        bed.data[82] = 9.9;
        bed.data[70] = 10.52;
        bed.data[81] = 10.2;
        bed.data[44] = 9.5;
        bed.data[43] = 9.5; // No wrap to the previous row.
        bed.data[49] = 9.9;
        let field = RiverStage::new(&bed, &depth, &water, 1.0).unwrap();
        assert_eq!(field.sample(5, 4, 0.0).0, 0.0);
        assert_eq!(field.sample(5, 7, 0.48).0, 0.0);
        assert!((field.sample(5, 7, 0.55).0 - 0.65).abs() < 0.001);
        assert_eq!(field.sample(5, 6, 0.55).0, 0.0);
        assert_eq!(field.sample(5, 7, 0.0).0, 0.0);
        assert_eq!(field.sample(10, 3, 1.0).0, 0.0);
        assert_eq!(field.sample(11, 4, 1.0).0, 0.0);
    }

    #[test]
    fn signed_levels_separate_springs_from_a_seasonal_channel() {
        let (bed, depth, water) = valley();
        let field = RiverStage::new(&bed, &depth, &water, 1.0).unwrap();
        let dry = [[-0.6, 0.2]];
        assert!(field.valid_levels(&dry));
        assert!(!field.valid_levels(&[]));
        assert!(!field.valid_levels(&[[f32::NAN, 0.0]]));
        assert!(!field.valid_levels(&[[0.0, 1.1]]));
        assert_eq!(field.sample_local(5, 5, &dry), (0.0, [0.0; 2]));
        assert!((field.sample_local(0, 5, &dry).0 - 0.7).abs() < 1e-5);
        assert_eq!(field.sample_local(5, 5, &[[0.3; 2]]), field.sample(5, 5, 0.3));
        let stats = field.catchments(&bed).unwrap();
        assert_eq!(stats.len(), 1);
        assert!(stats[0][0] > 0.0 && stats[0][0] <= 121.0 && stats[0][1] <= stats[0][2]);
    }

    #[test]
    fn a_tributary_meets_the_receiving_channel() {
        let (bed, depth, mut water) = valley();
        let mut below = water.rivers[0].clone();
        for p in &mut below.points {
            p.x_m += 11.0;
        }
        water.rivers[0].end = CourseEnd::River(1);
        water.rivers.push(below);
        let stage = RiverStage::new(&bed, &depth, &water, 1.0).unwrap();
        let levels = [[0.0; 2], [0.7; 2]];
        assert_eq!(stage.sample_local(5, 5, &levels).0, 0.5);
        assert!((stage.sample_local(10, 5, &levels).0 - 1.2).abs() < 1e-5);
    }

    #[test]
    fn current_follows_the_bed_and_caps_at_the_mesh_peak() {
        let (mut bed, mut depth, water) = valley();
        bed.data[0] = 3.0;
        depth.data[0] = 2.0;
        let field = RiverStage::new(&bed, &depth, &water, 1.0).unwrap();
        let base = field.sample(5, 5, -1.0);
        let high = field.sample(5, 5, 2.0);
        assert_eq!(base.0, 0.5);
        let other = RiverStage::new(&bed, &depth, &water, 0.1).unwrap();
        assert!((other.sample(5, 5, 0.0).1[0] - base.1[0]).abs() < 1e-5);
        assert!(base.1[0] > 0.0 && base.1[1].abs() < 0.001 && high.1[0] > base.1[0]);
        assert_eq!(high.0, 1.5);
        assert_eq!(field.peak_grid(1.0).data[60], high.0);
        assert_eq!(field.sample(0, 0, 1.0), (2.0, [0.0; 2]));
        assert_eq!(field.sample(5, 5, f32::NAN), base);
        assert!(RiverStage::new(&bed, &depth, &water, f32::INFINITY).is_err());
        bed.data.pop();
        assert!(RiverStage::new(&bed, &depth, &water, 1.0).is_err());
    }
}
