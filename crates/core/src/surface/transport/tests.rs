use super::*;
use crate::{LakeWater, RiverCourse};

fn river(start: [f32; 2], end: [f32; 2], outlet: CourseEnd) -> RiverCourse {
    let points = (0..=10)
        .map(|i| {
            let t = i as f32 / 10.0;
            CoursePoint {
                x_m: start[0] + (end[0] - start[0]) * t,
                z_m: start[1] + (end[1] - start[1]) * t,
                surface_m: 10.0 - t,
                width_m: 1.0 + 2.0 * t,
                depth_m: 0.3,
            }
        })
        .collect();
    RiverCourse {
        drawn: None,
        from_lake: None,
        points,
        end: outlet,
    }
}

fn lake() -> LakeWater {
    LakeWater {
        drawn: 0,
        x_m: 0.0,
        z_m: 0.0,
        level_m: 9.0,
        area_m2: 500.0,
    }
}

fn junction() -> Water {
    Water {
        rivers: vec![
            river([0.0, 0.0], [40.0, 0.0], CourseEnd::Edge),
            river([24.0, -10.0], [24.0, 0.0], CourseEnd::River(0)),
            river([28.0, 10.0], [28.0, 0.0], CourseEnd::River(0)),
        ],
        lakes: vec![],
    }
}

#[test]
fn renderer_uses_distance_along_the_course_including_short_and_repeated_segments() {
    use super::super::{catchments::Confluence, Place};
    let mut course = river([0.0, 0.0], [40.0, 0.0], CourseEnd::Edge);
    course.points.truncate(4);
    course.points[1].x_m = 1.0;
    course.points[2].x_m = 1.0;
    let line = CourseLine::new(&course);
    let fraction = |stretch, share| {
        Confluence::at(&line, Place { course: 0, stretch, share, beyond_m: 0.0 }).fraction
    };
    assert_eq!(fraction(0, 0.0), 0.0);
    assert_eq!(fraction(1, 0.5), 1.0 / 12.0);
    assert_eq!(fraction(2, 0.5), 6.5 / 12.0);
    assert_eq!(fraction(2, 1.0), 1.0);
}

#[test]
fn renderer_spans_are_contiguous_and_stop_at_each_mouth() {
    let water = junction();
    let graph = WaterTransport::new(&water, 10.0).unwrap();
    assert_eq!(graph.river_span(0), Some(0..4));
    assert_eq!(graph.river_span(1), Some(4..5));
    assert_eq!(graph.river_span(2), Some(5..6));
    assert_eq!(graph.river_span(3), None);
    assert_eq!(graph.reaches()[4].outlets, vec![2]);
    let single = WaterTransport::new(&water, 100.0).unwrap();
    assert_eq!(single.river_span(2), Some(2..3));
    assert_eq!(single.reaches()[2].outlets, vec![0]);
}

#[test]
fn confluences_join_at_the_mouth_without_backflow_or_skipping() {
    let graph = WaterTransport::new(&junction(), 10.0).unwrap();
    assert_eq!(graph.reaches().len(), 6);
    assert_eq!(graph.reaches()[2].centre, [25.0, 9.375, 0.0]);
    assert_eq!(graph.reaches()[2].channel_m, [10.0, 2.25, 0.3]);
    assert_eq!(graph.river_reach(0, 24.0, 2.1), Some(2));
    assert_eq!(graph.river_reach(0, 40.0, 0.0), Some(3));
    assert_eq!(graph.river_reach(0, -1.0, 0.0), Some(0));
    assert_eq!(graph.river_reach(0, f32::NAN, 0.0), None);
    assert_eq!(graph.river_reach(3, 0.0, 0.0), None);
    assert_eq!(graph.lake_reach(usize::MAX), None);
    let loads = [0., 2., 0., 0., 4., 8.];
    let first = graph.route(&loads, &[1.; 6]).unwrap();
    assert_eq!(first, [0., 0., 14., 0., 0., 0.]);
    let second = graph.route(&first, &[0.5; 6]).unwrap();
    assert_eq!(second, [0., 0., 7., 7., 0., 0.]);
    assert_eq!(
        graph.route(&second, &[1.; 6]).unwrap(),
        [0., 0., 0., 7., 0., 0.]
    );
}

#[test]
fn a_closed_basin_keeps_everything_and_open_lakes_share_outflow() {
    let mut water = Water {
        rivers: vec![river([-10., 0.], [0., 0.], CourseEnd::Lake(0))],
        lakes: vec![lake()],
    };
    let closed = WaterTransport::new(&water, 10.).unwrap();
    assert_eq!(closed.lake_reach(0), Some(1));
    assert_eq!(closed.route(&[1., 2.], &[1., 1.]).unwrap(), [0., 3.]);
    for x in [-10., 10.] {
        let mut outlet = river([0., 0.], [x, 0.], CourseEnd::Edge);
        outlet.from_lake = Some(0);
        water.rivers.push(outlet);
    }
    let graph = WaterTransport::new(&water, 10.).unwrap();
    let next = graph.route(&[2., 0., 0., 4.], &[1., 0., 0., 0.25]).unwrap();
    assert_eq!(next, [0., 0.5, 0.5, 5.]);
    assert_eq!(graph.route(&next, &[0.; 4]).unwrap(), next);
}

#[test]
fn release_is_simultaneous_whichever_way_rivers_are_stored() {
    let mut water = junction();
    water.rivers.swap(0, 2);
    water.rivers[0].end = CourseEnd::River(2);
    water.rivers[1].end = CourseEnd::River(2);
    let graph = WaterTransport::new(&water, 10.0).unwrap();
    let loads = [8., 4., 0., 2., 0., 0.];
    assert_eq!(
        graph.route(&loads, &[1.; 6]).unwrap(),
        [0., 0., 0., 0., 14., 0.]
    );
}

#[test]
fn duplicate_or_single_points_are_bounded() {
    let mut water = junction();
    water.rivers[0].points.truncate(1);
    let p = water.rivers[0].points[0];
    water.rivers[1].points.fill(p);
    let graph = WaterTransport::new(&water, f32::MIN_POSITIVE).unwrap();
    assert_eq!(graph.reaches().len(), 13);
    assert_eq!(graph.river_reach(1, 5., 0.), Some(1));
    assert_eq!(graph.reaches()[1].outlets, [0]);
}

#[test]
fn invalid_geometry_or_load_is_refused() {
    let mut water = junction();
    let graph = WaterTransport::new(&water, 10.).unwrap();
    assert!(graph.route(&[1.; 5], &[0.; 6]).is_none());
    assert!(graph.route(&[1.; 6], &[0.; 5]).is_none());
    for bad in [f64::NAN, f64::INFINITY, -0.1] {
        assert!(graph.route(&[bad; 6], &[0.; 6]).is_none());
        assert!(graph.route(&[1.; 6], &[bad; 6]).is_none());
    }
    assert!(graph.route(&[f64::MAX; 6], &[1.; 6]).is_none());
    assert!(graph.route(&[1.; 6], &[1.1; 6]).is_none());
    for length in [0., -1., f32::NAN, f32::INFINITY] {
        assert!(WaterTransport::new(&water, length).is_err());
    }
    water.rivers[1].end = CourseEnd::River(1);
    assert!(WaterTransport::new(&water, 10.).is_err());
    water.rivers[1].end = CourseEnd::Lake(999);
    assert!(WaterTransport::new(&water, 10.).is_err());
    water.rivers[1].end = CourseEnd::Edge;
    water.rivers[1].points.clear();
    assert!(WaterTransport::new(&water, 10.).is_err());
}
