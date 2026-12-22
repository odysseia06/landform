//! Passive tracers on a water network. The caller keeps all mutable loads.
use crate::world::LandformWorld;
use godot::prelude::*;
use landform_core::surface::transport::{Owner, Reach, WaterTransport};

/// Route a nonnegative scalar between river reaches and lake outlets.
/// Pass one mass and mobile fraction per reach. Use a separate mass array
/// for each tracer. Loading a new world requires preparing a new network.
#[derive(GodotClass)]
#[class(tool, init, base = RefCounted)]
pub struct LandformWaterTransport {
    graph: Option<WaterTransport>,
    source_id: i64,
}

impl LandformWaterTransport {
    fn reach(&self, index: i64) -> Option<&Reach> {
        self.graph.as_ref()?.reaches().get(index as usize)
    }
}

#[godot_api]
impl LandformWaterTransport {
    /// Replace this graph only on success.
    #[func]
    fn prepare(&mut self, world: Option<Gd<LandformWorld>>, target_m: f32) -> bool {
        let Some(world) = world else { return false };
        let Ok(graph) = WaterTransport::new(world.bind().water(), target_m) else {
            return false;
        };
        self.source_id = world.instance_id().to_i64();
        self.graph = Some(graph);
        true
    }

    /// Triples in river order: first reach, count and receiving river reach
    /// (-1 at a lake or map edge). Require the same generated world as the view.
    #[func]
    fn river_layout(&self, world: Option<Gd<LandformWorld>>) -> PackedInt32Array {
        let (Some(graph), Some(world)) = (&self.graph, world) else {
            return PackedInt32Array::new();
        };
        if self.source_id != world.instance_id().to_i64() {
            return PackedInt32Array::new();
        }
        let mut layout = Vec::new();
        for i in 0..world.bind().water().rivers.len() {
            let Some(span) = graph.river_span(i) else {
                return PackedInt32Array::new();
            };
            let outlet = graph.reaches()[span.end - 1].outlets.first().copied()
                .filter(|&id| matches!(graph.reaches()[id].owner, Owner::River(_)));
            layout.extend([span.start as i32, span.len() as i32, outlet.map_or(-1, |id| id as i32)]);
        }
        PackedInt32Array::from(layout.as_slice())
    }

    #[func]
    fn reach_count(&self) -> i64 {
        self.graph.as_ref().map_or(0, |g| g.reaches().len() as i64)
    }

    /// Project world X and Z onto a known river. This is not a wetness test.
    #[func]
    fn river_reach(&self, river: i64, point: Vector3) -> i64 {
        self.graph
            .as_ref()
            .and_then(|g| g.river_reach(river as usize, point.x, point.z))
            .map_or(-1, |i| i as i64)
    }

    #[func]
    fn lake_reach(&self, lake: i64) -> i64 {
        self.graph
            .as_ref()
            .and_then(|g| g.lake_reach(lake as usize))
            .map_or(-1, |i| i as i64)
    }

    /// River and lake indices. Only the matching component is nonnegative.
    #[func]
    fn reach_owner(&self, index: i64) -> Vector2i {
        match self.reach(index).map(|r| r.owner) {
            Some(Owner::River(i)) => Vector2i::new(i as i32, -1),
            Some(Owner::Lake(i)) => Vector2i::new(-1, i as i32),
            None => Vector2i::new(-1, -1),
        }
    }

    #[func]
    fn reach_centre(&self, index: i64) -> Vector3 {
        self.reach(index)
            .map_or(Vector3::ZERO, |r| Vector3::from_array(r.centre))
    }

    /// Channel length, midpoint width and midpoint deep-line depth in metres.
    #[func]
    fn channel_size(&self, index: i64) -> Vector3 {
        self.reach(index)
            .map_or(Vector3::ZERO, |r| Vector3::from_array(r.channel_m))
    }

    #[func]
    fn receivers(&self, index: i64) -> PackedInt32Array {
        self.reach(index)
            .map(|r| r.outlets.iter().map(|&i| i as i32).collect())
            .unwrap_or_default()
    }

    #[func]
    fn exports_at_edge(&self, index: i64) -> bool {
        self.reach(index).is_some_and(|r| r.exports)
    }

    /// Simultaneous one-link transfer. Empty result on invalid inputs.
    #[func]
    fn route(&self, mass: PackedFloat64Array, mobile: PackedFloat64Array) -> PackedFloat64Array {
        self.graph
            .as_ref()
            .and_then(|g| g.route(mass.as_slice(), mobile.as_slice()))
            .map(|values| PackedFloat64Array::from(values.as_slice()))
            .unwrap_or_default()
    }
}
