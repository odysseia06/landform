//! Conservative transport of an arbitrary scalar on a generated water network.
//! Applications own the amounts, choose the step length and supply the mobile
//! fraction in each reach. The graph has no dependency on a renderer or clock.
use super::CourseLine;
use crate::{CourseEnd, CoursePoint, LandformError, Water};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Owner {
    River(usize),
    Lake(usize),
}

#[derive(Debug)]
pub struct Reach {
    pub owner: Owner,
    /// Midpoint or lake centre (X, surface elevation, Z), in metres.
    pub centre: [f32; 3],
    /// Along-channel length, width and deep-line depth at the midpoint.
    /// A lake is one compartment with no channel dimensions.
    pub channel_m: [f32; 3],
    /// Indices of receivers. Multiple outlets share a lake's outflow.
    pub outlets: Vec<usize>,
    /// A map edge exports the released load. A closed lake retains it.
    pub exports: bool,
}

struct Course {
    first: usize,
    count: usize,
    // Polyline in XZ with distance from source. No borrowed world data.
    points: Vec<[f64; 3]>,
}

impl Course {
    fn project(&self, x: f64, z: f64) -> usize {
        let mut distance = f64::INFINITY;
        let mut along = 0.0;
        for pair in self.points.windows(2) {
            let [ax, az, a] = pair[0];
            let [bx, bz, b] = pair[1];
            let (dx, dz) = (bx - ax, bz - az);
            let squared = dx * dx + dz * dz;
            if squared == 0.0 {
                continue;
            }
            let t = (((x - ax) * dx + (z - az) * dz) / squared).clamp(0.0, 1.0);
            let away = (ax + t * dx - x).powi(2) + (az + t * dz - z).powi(2);
            if away < distance {
                distance = away;
                along = a + t * (b - a);
            }
        }
        let length = self.points.last().unwrap()[2];
        let k = if length > 0.0 {
            (along / length * self.count as f64) as usize
        } else {
            0
        };
        self.first + k.min(self.count - 1)
    }
}

pub struct WaterTransport {
    courses: Vec<Course>,
    first_lake: usize,
    reaches: Vec<Reach>,
}

impl WaterTransport {
    /// Rivers in world order, subdivided upstream first, then lakes in world
    /// order. The reach count of each river is capped at its number of points.
    pub fn new(water: &Water, target_m: f32) -> Result<Self, LandformError> {
        let invalid = || {
            LandformError::BadConfig(
                "Transport requires finite water geometry and valid connections.".into(),
            )
        };
        if !target_m.is_finite() || target_m <= 0.0 {
            return Err(LandformError::BadConfig(
                "Transport requires a positive finite reach length.".into(),
            ));
        }
        let mut courses = Vec::new();
        let mut reaches = Vec::new();
        for (i, river) in water.rivers.iter().enumerate() {
            if river.points.is_empty()
                || river.points.iter().any(|p| {
                    ![p.x_m, p.z_m, p.surface_m, p.width_m, p.depth_m]
                        .into_iter()
                        .all(f32::is_finite)
                        || p.depth_m < 0.0
                        || p.width_m < 0.0
                })
            {
                return Err(invalid());
            }
            let line = CourseLine::new(river);
            let length = *line.along_m.last().unwrap();
            if length > f32::MAX as f64 {
                return Err(invalid());
            }
            let count =
                ((length / f64::from(target_m)).round() as usize).clamp(1, river.points.len());
            let first = reaches.len();
            let span = length / count as f64;
            for k in 0..count {
                let midpoint = span * (k as f64 + 0.5);
                let b = line
                    .along_m
                    .partition_point(|&d| d < midpoint)
                    .min(river.points.len() - 1);
                let a = b.saturating_sub(1);
                let gap = line.along_m[b] - line.along_m[a];
                let t = if gap > 0.0 {
                    (midpoint - line.along_m[a]) / gap
                } else {
                    0.0
                };
                let mix = |f: fn(CoursePoint) -> f32| {
                    (f64::from(f(river.points[a])) * (1.0 - t) + f64::from(f(river.points[b])) * t)
                        as f32
                };
                reaches.push(Reach {
                    owner: Owner::River(i),
                    centre: [mix(|p| p.x_m), mix(|p| p.surface_m), mix(|p| p.z_m)],
                    channel_m: [span as f32, mix(|p| p.width_m), mix(|p| p.depth_m)],
                    outlets: if k + 1 < count {
                        vec![first + k + 1]
                    } else {
                        vec![]
                    },
                    exports: false,
                });
            }
            courses.push(Course {
                first,
                count,
                points: line
                    .points
                    .into_iter()
                    .zip(line.along_m)
                    .map(|([x, z], d)| [x, z, d])
                    .collect(),
            });
        }
        let first_lake = reaches.len();
        for (i, lake) in water.lakes.iter().enumerate() {
            let centre = [lake.x_m, lake.level_m, lake.z_m];
            if !centre.into_iter().all(f32::is_finite) {
                return Err(invalid());
            }
            reaches.push(Reach {
                owner: Owner::Lake(i),
                centre,
                channel_m: [0.0; 3],
                outlets: vec![],
                exports: false,
            });
        }
        let lake_id = |lake: usize| {
            water
                .lakes
                .get(lake)
                .map(|_| first_lake + lake)
                .ok_or_else(invalid)
        };
        for (i, river) in water.rivers.iter().enumerate() {
            let course = &courses[i];
            if let Some(lake) = river.from_lake {
                reaches[lake_id(lake)?].outlets.push(course.first);
            }
            let end = &mut reaches[course.first + course.count - 1];
            match river.end {
                CourseEnd::Edge => end.exports = true,
                CourseEnd::Lake(lake) => end.outlets.push(lake_id(lake)?),
                CourseEnd::River(id) => {
                    let receiver = courses.get(id).filter(|_| id != i).ok_or_else(invalid)?;
                    let [x, z, _] = *course.points.last().unwrap();
                    end.outlets.push(receiver.project(x, z));
                }
            }
        }
        Ok(Self {
            courses,
            first_lake,
            reaches,
        })
    }

    pub fn reaches(&self) -> &[Reach] {
        &self.reaches
    }

    /// Ordered reach IDs for one river, excluding all receivers.
    pub fn river_span(&self, river: usize) -> Option<std::ops::Range<usize>> {
        let course = self.courses.get(river)?;
        Some(course.first..course.first + course.count)
    }

    /// Project onto one known river, such as the stage's course at a cell.
    pub fn river_reach(&self, course: usize, x: f32, z: f32) -> Option<usize> {
        if !x.is_finite() || !z.is_finite() {
            return None;
        }
        Some(
            self.courses
                .get(course)?
                .project(f64::from(x), f64::from(z)),
        )
    }

    pub fn lake_reach(&self, lake: usize) -> Option<usize> {
        let i = self.first_lake.checked_add(lake)?;
        self.reaches.get(i).map(|_| i)
    }

    /// Route one simultaneous step. Each unit of mobile mass traverses at
    /// most one link. A caller may substep for long time intervals. Invalid
    /// input or nonfinite output returns None without changing either input.
    pub fn route(&self, mass: &[f64], mobile: &[f64]) -> Option<Vec<f64>> {
        let count = self.reaches.len();
        if mass.len() != count || mobile.len() != count {
            return None;
        }
        let mut next = vec![0.0; count];
        for (i, r) in self.reaches.iter().enumerate() {
            let load = mass[i];
            let fraction = mobile[i];
            if !load.is_finite() || load < 0.0 || !(0.0..=1.0).contains(&fraction) {
                return None;
            }
            let released = if r.exports || !r.outlets.is_empty() {
                load * fraction
            } else {
                0.0
            };
            next[i] += load - released;
            for &j in &r.outlets {
                next[j] += released / r.outlets.len() as f64;
            }
        }
        next.iter().all(|x| x.is_finite()).then_some(next)
    }
}

#[cfg(test)]
mod tests;
