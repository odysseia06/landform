//! Local drainage areas and per-course water levels for RiverStage.
use super::stage::RiverStage;
use super::{CourseLine, Place};
use crate::analysis::coarsen;
use crate::flow::{fill, neighbours};
use crate::{CourseEnd, Grid, LandformError};

#[derive(Clone, Copy, Debug, Default)]
pub struct Confluence {
    /// Position along this course, from the head (0) to the mouth (1).
    pub fraction: f32,
    pub downstream: Option<usize>,
    pub mouth_share: f32,
    pub head_share: f32,
}

impl Confluence {
    pub(super) fn at(line: &CourseLine, place: Place) -> Self {
        let (a, b) = line.ends(place.stretch);
        let along = line.along_m[a] + (line.along_m[b] - line.along_m[a]) * place.share;
        let length = line.along_m.last().copied().unwrap_or_default();
        let fade = |x: f64| (1.0 - super::smooth_step(x.clamp(0.0, 1.0))) as f32;
        let mut result = Self::default();
        if length > 0.0 {
            result.fraction = (along / length).clamp(0.0, 1.0) as f32;
            if line.course.from_lake.is_none() {
                result.head_share = fade(along / (length * 0.35).min(60.0));
            }
            if !matches!(line.course.end, CourseEnd::Edge) {
                result.mouth_share = fade((length - along) / (length * 0.35).min(32.0));
                if let CourseEnd::River(index) = line.course.end {
                    result.downstream = Some(index);
                }
            }
        }
        result
    }

    /// Modeled rise relative to the bed's generated waterline. The pair is
    /// [body of course, source]. Lake mouths meet the original lake level.
    pub fn rise(&self, course: usize, levels: &[[f32; 2]]) -> f32 {
        let Some(&[body, head]) = levels.get(course) else { return 0.0 };
        let local = body + self.head_share * (head - body);
        let downstream = self.downstream.and_then(|i| levels.get(i)).map_or(0.0, |x| x[0]);
        local + self.mouth_share * (downstream - local)
    }
}

impl RiverStage {
    /// Delineate local catchments, excluding land already drained to another
    /// watercourse. Return [area m², mean elevation m, peak elevation m] per
    /// course. No local grid cells gives a zero triple.
    pub fn catchments(&self, heights: &Grid<f32>) -> Result<Vec<[f32; 3]>, LandformError> {
        if heights.width != self.size
            || heights.height != self.size
            || heights.data.len() != self.size * self.size
            || heights.cell_size != self.cell_m
            || heights.data.iter().any(|v| !v.is_finite())
        {
            return Err(LandformError::BadConfig(
                "Catchments require the stage's original terrain grid.".into(),
            ));
        }
        let grid = coarsen(heights);
        let (w, h) = (grid.width, grid.height);
        let step = (grid.cell_size / heights.cell_size).round().max(1.0) as usize;
        let surface = fill(&grid);
        let mut order: Vec<usize> = (0..surface.len()).collect();
        order.sort_unstable_by(|&a, &b| surface[a].total_cmp(&surface[b]).then(a.cmp(&b)));
        let mut sinks = vec![None; surface.len()];
        // The deepest permanent channel in each block takes precedence.
        // Use original cell index for a deterministic tie at a junction.
        for (&index, cell) in &self.cells {
            if cell.sill_m >= 0.0 && cell.course.is_some() {
                continue;
            }
            let block = (index / self.size / step) * w + index % self.size / step;
            let priority = (cell.base_m.to_bits(), index);
            if sinks[block].is_none_or(|old| priority > old) {
                sinks[block] = Some(priority);
            }
        }
        let mut assigned = vec![None; surface.len()];
        let mut sums = vec![[0.0_f64, 0.0, f64::NEG_INFINITY]; self.course_count];
        for c in order {
            if let Some((_, k)) = sinks[c] {
                assigned[c] = self.cells[&k].course;
            } else {
                let mut best = 0.0;
                for (n, distance) in neighbours(w, h, c) {
                    let grade = (surface[c] - surface[n]) / distance;
                    if grade > best {
                        best = grade;
                        assigned[c] = assigned[n];
                    }
                }
            }
            if let Some(id) = assigned[c] {
                let (x, z) = ((c % w) * step, (c / w) * step);
                let area = (step.min(self.size - x) * step.min(self.size - z)) as f64 * f64::from(self.cell_m).powi(2);
                let sum = &mut sums[id];
                let elevation = f64::from(grid.data[c]);
                sum[0] += area;
                sum[1] += area * elevation;
                sum[2] = sum[2].max(elevation);
            }
        }
        Ok(sums
            .into_iter()
            .map(|[area, volume, peak]| {
                if area > 0.0 {
                    [area as f32, (volume / area) as f32, peak as f32]
                } else {
                    [0.0; 3]
                }
            })
            .collect())
    }

    pub fn course_count(&self) -> usize {
        self.course_count
    }
    pub fn valid_levels(&self, levels: &[[f32; 2]]) -> bool {
        levels.len() == self.course_count && levels.iter().flatten().all(|m| m.is_finite() && m.abs() <= self.limit_m)
    }
    pub fn sample_local(&self, x: usize, z: usize, levels: &[[f32; 2]]) -> (f32, [f32; 2]) {
        let Some(cell) = self.cell(x, z) else { return (0.0, [0.0; 2]) };
        let level = cell.course.map_or(0.0, |id| cell.junction.rise(id, levels));
        self.sample_column(cell, level.clamp(-self.limit_m, self.limit_m))
    }
}
