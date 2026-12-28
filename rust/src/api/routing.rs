use crate::routing::curvature::analyze_polyline6;

#[derive(Debug, Clone)]
pub struct RouteLatLon {
    pub lat: f64,
    pub lon: f64,
}

#[derive(Debug, Clone)]
pub struct ScoredRouteDto {
    /// Original index inside the input list so Flutter can match Valhalla summary/ETA.
    pub source_index: u32,
    pub distance_km: f64,
    pub twist_deg_per_km: f64,
    pub straight_fraction: f64,
    pub corner_count: u32,
    pub hairpin_count: u32,
    pub flow_score: u32,
    pub points: Vec<RouteLatLon>,
}

/// Decodes each Valhalla polyline6 alternate, computes Chicane Flow Score (0 to 100),
/// and returns them sorted best-curvy first.
pub fn rank_valhalla_routes(polylines6: Vec<String>) -> Vec<ScoredRouteDto> {
    let mut scored = Vec::with_capacity(polylines6.len());
    for (idx, poly) in polylines6.iter().enumerate() {
        if let Ok(m) = analyze_polyline6(poly) {
            scored.push(ScoredRouteDto {
                source_index: idx as u32,
                distance_km: m.distance_km,
                twist_deg_per_km: m.twist_deg_per_km,
                straight_fraction: m.straight_fraction,
                corner_count: m.corner_count,
                hairpin_count: m.hairpin_count,
                flow_score: m.flow_score,
                points: m
                    .points
                    .into_iter()
                    .map(|(lat, lon)| RouteLatLon { lat, lon })
                    .collect(),
            });
        }
    }
    scored.sort_by(|a, b| b.flow_score.cmp(&a.flow_score));
    scored
}
