const EARTH_RADIUS_M: f64 = 6_371_000.0;
const DEG_TO_RAD: f64 = 0.017453292519943295;
const RAD_TO_DEG: f64 = 57.29577951308232;
const RESAMPLE_STEP_M: f64 = 25.0;

#[derive(Debug, Clone)]
pub struct RouteMetrics {
    pub distance_km: f64,
    pub twist_deg_per_km: f64,
    pub straight_fraction: f64,
    pub corner_count: u32,
    pub hairpin_count: u32,
    pub flow_score: u32,
    pub points: Vec<(f64, f64)>,
}

/// Decodes a Valhalla polyline6 string (1e6 precision) into (lat, lon) pairs.
pub fn decode_polyline6(encoded: &str) -> Result<Vec<(f64, f64)>, &'static str> {
    let bytes = encoded.as_bytes();
    let mut index = 0usize;
    let mut lat: i64 = 0;
    let mut lon: i64 = 0;
    let mut out = Vec::with_capacity(bytes.len() / 3);

    while index < bytes.len() {
        lat += decode_delta(bytes, &mut index)?;
        lon += decode_delta(bytes, &mut index)?;
        out.push((lat as f64 * 1e-6, lon as f64 * 1e-6));
    }

    Ok(out)
}

fn decode_delta(bytes: &[u8], index: &mut usize) -> Result<i64, &'static str> {
    let mut result: i64 = 0;
    let mut shift = 0u32;
    loop {
        if *index >= bytes.len() {
            return Err("truncated polyline6");
        }
        let raw = bytes[*index];
        *index += 1;
        if raw < 63 {
            return Err("invalid polyline6 byte");
        }
        let b = (raw - 63) as i64;
        if shift >= 60 {
            return Err("polyline6 overflow");
        }
        result |= (b & 0x1f) << shift;
        shift += 5;
        if b < 0x20 {
            break;
        }
    }
    let delta = if (result & 1) != 0 {
        !(result >> 1)
    } else {
        result >> 1
    };
    Ok(delta)
}

/// Resamples a polyline at uniform arc-length intervals so OSM vertex density
/// does not skew twist or corner metrics.
pub fn resample_uniform(coords: &[(f64, f64)], step_m: f64) -> Vec<(f64, f64)> {
    if coords.len() < 2 || step_m <= 0.0 {
        return coords.to_vec();
    }

    let mut out = Vec::with_capacity(coords.len());
    out.push(coords[0]);

    let mut accum = 0.0;
    let mut seg_start = coords[0];

    for &seg_end in &coords[1..] {
        let mut p0 = seg_start;
        let mut remaining = haversine_m(p0.0, p0.1, seg_end.0, seg_end.1);
        while remaining > 0.0 && accum + remaining >= step_m {
            let need = step_m - accum;
            let t = (need / remaining).clamp(0.0, 1.0);
            let np = (p0.0 + (seg_end.0 - p0.0) * t, p0.1 + (seg_end.1 - p0.1) * t);
            out.push(np);
            p0 = np;
            remaining = haversine_m(p0.0, p0.1, seg_end.0, seg_end.1);
            accum = 0.0;
        }
        accum += remaining;
        seg_start = seg_end;
    }

    if let Some(&last) = coords.last() {
        if let Some(&prev) = out.last() {
            if haversine_m(prev.0, prev.1, last.0, last.1) > 1.0 {
                out.push(last);
            }
        }
    }

    out
}

/// Decodes a Valhalla polyline6 route and computes Chicane's 0 to 100 Flow Score.
pub fn analyze_polyline6(encoded: &str) -> Result<RouteMetrics, &'static str> {
    let raw = decode_polyline6(encoded)?;
    let metrics = analyze_coords(&raw);
    Ok(metrics)
}

pub fn analyze_coords(raw: &[(f64, f64)]) -> RouteMetrics {
    if raw.len() < 2 {
        return RouteMetrics {
            distance_km: 0.0,
            twist_deg_per_km: 0.0,
            straight_fraction: 1.0,
            corner_count: 0,
            hairpin_count: 0,
            flow_score: 0,
            points: raw.to_vec(),
        };
    }

    let mut total_m = 0.0;
    for w in raw.windows(2) {
        total_m += haversine_m(w[0].0, w[0].1, w[1].0, w[1].1);
    }
    let distance_km = total_m / 1000.0;

    let resampled = resample_uniform(raw, RESAMPLE_STEP_M);
    if resampled.len() < 3 || distance_km <= 0.01 {
        return RouteMetrics {
            distance_km,
            twist_deg_per_km: 0.0,
            straight_fraction: 1.0,
            corner_count: 0,
            hairpin_count: 0,
            flow_score: 0,
            points: raw.to_vec(),
        };
    }

    // Heading deltas between consecutive 25 m segments.
    let mut deltas = Vec::with_capacity(resampled.len().saturating_sub(2));
    for i in 0..(resampled.len() - 2) {
        let b1 = bearing_deg(resampled[i], resampled[i + 1]);
        let b2 = bearing_deg(resampled[i + 1], resampled[i + 2]);
        deltas.push(wrap_angle_deg(b2 - b1));
    }

    let mut twist_sum = 0.0;
    let mut straight_run = 0usize;
    let mut long_straight_segs = 0usize;

    // Corner state machine: merge adjacent same-sign turning samples.
    let mut in_corner = false;
    let mut corner_sign = 0.0_f64;
    let mut corner_accum_deg = 0.0_f64;
    let mut corner_count = 0u32;

    for &d in &deltas {
        let abs_d = d.abs();
        if abs_d >= 1.5 {
            twist_sum += abs_d.min(120.0);
        }

        if abs_d < 3.0 {
            straight_run += 1;
            if straight_run == 20 {
                // Retroactively count the 500 m straight once threshold is reached.
                long_straight_segs += 20;
            } else if straight_run > 20 {
                long_straight_segs += 1;
            }
        } else {
            straight_run = 0;
        }

        if abs_d >= 6.0 {
            let sign = d.signum();
            if !in_corner {
                in_corner = true;
                corner_sign = sign;
                corner_accum_deg = abs_d;
            } else if (sign - corner_sign).abs() < 0.1 {
                corner_accum_deg += abs_d;
            } else {
                if corner_accum_deg >= 18.0 {
                    corner_count += 1;
                }
                corner_sign = sign;
                corner_accum_deg = abs_d;
            }
        } else if in_corner {
            if corner_accum_deg >= 18.0 {
                corner_count += 1;
            }
            in_corner = false;
            corner_accum_deg = 0.0;
        }
    }
    if in_corner && corner_accum_deg >= 18.0 {
        corner_count += 1;
    }

    // Detect hairpins: >= 75 deg cumulative turn within a 75 m sliding window (3 samples),
    // with a cooldown so one wide switchback counts once.
    let mut hairpin_count = 0u32;
    let mut cooldown = 0usize;
    for i in 0..deltas.len() {
        if cooldown > 0 {
            cooldown -= 1;
            continue;
        }
        let end = (i + 3).min(deltas.len());
        let net: f64 = deltas[i..end].iter().sum();
        if net.abs() >= 75.0 {
            hairpin_count += 1;
            cooldown = 3;
        }
    }

    let twist_deg_per_km = twist_sum / distance_km;
    let straight_fraction = (long_straight_segs as f64 / deltas.len().max(1) as f64).clamp(0.0, 1.0);

    // Weighted Flow Score tuned so flat expressways sit near 0-15 and ghat passes reach 70-100.
    let twist_norm = (twist_deg_per_km / 220.0).clamp(0.0, 1.0);
    let hairpin_bonus = ((hairpin_count as f64 / distance_km.max(0.5)) * 0.45).clamp(0.0, 1.0);
    let raw_score = 0.76 * twist_norm + 0.24 * hairpin_bonus - 0.22 * straight_fraction;
    let flow_score = (raw_score * 100.0).clamp(0.0, 100.0).round() as u32;

    RouteMetrics {
        distance_km,
        twist_deg_per_km,
        straight_fraction,
        corner_count,
        hairpin_count,
        flow_score,
        points: raw.to_vec(),
    }
}

fn bearing_deg(a: (f64, f64), b: (f64, f64)) -> f64 {
    let lat1 = a.0 * DEG_TO_RAD;
    let lat2 = b.0 * DEG_TO_RAD;
    let d_lon = (b.1 - a.1) * DEG_TO_RAD;
    let y = d_lon.sin() * lat2.cos();
    let x = lat1.cos() * lat2.sin() - lat1.sin() * lat2.cos() * d_lon.cos();
    y.atan2(x) * RAD_TO_DEG
}

fn wrap_angle_deg(mut deg: f64) -> f64 {
    while deg > 180.0 {
        deg -= 360.0;
    }
    while deg < -180.0 {
        deg += 360.0;
    }
    deg
}

fn haversine_m(lat1: f64, lon1: f64, lat2: f64, lon2: f64) -> f64 {
    let d_lat = (lat2 - lat1) * DEG_TO_RAD;
    let d_lon = (lon2 - lon1) * DEG_TO_RAD;
    let a = (d_lat * 0.5).sin().powi(2)
        + (lat1 * DEG_TO_RAD).cos() * (lat2 * DEG_TO_RAD).cos() * (d_lon * 0.5).sin().powi(2);
    let c = 2.0 * a.sqrt().atan2((1.0 - a).max(0.0).sqrt());
    EARTH_RADIUS_M * c
}

#[cfg(test)]
mod tests {
    use super::*;

    fn encode_polyline6_test(coords: &[(f64, f64)]) -> String {
        let mut out = String::new();
        let mut prev_lat = 0i64;
        let mut prev_lon = 0i64;
        for &(lat, lon) in coords {
            let ilat = (lat * 1e6).round() as i64;
            let ilon = (lon * 1e6).round() as i64;
            encode_val(ilat - prev_lat, &mut out);
            encode_val(ilon - prev_lon, &mut out);
            prev_lat = ilat;
            prev_lon = ilon;
        }
        out
    }

    fn encode_val(v: i64, out: &mut String) {
        let mut n = if v < 0 { !(v << 1) } else { v << 1 };
        while n >= 0x20 {
            out.push((((0x20 | (n & 0x1f)) + 63) as u8) as char);
            n >>= 5;
        }
        out.push(((n + 63) as u8) as char);
    }

    #[test]
    fn polyline6_round_trips_cleanly() {
        let src = vec![(18.445500, 73.428200), (18.451234, 73.439876), (18.460001, 73.420123)];
        let encoded = encode_polyline6_test(&src);
        let decoded = decode_polyline6(&encoded).expect("decode should pass");
        assert_eq!(src.len(), decoded.len());
        for (a, b) in src.iter().zip(decoded.iter()) {
            assert!((a.0 - b.0).abs() < 1e-6);
            assert!((a.1 - b.1).abs() < 1e-6);
        }
    }

    #[test]
    fn twisty_ghat_outscores_straight_highway() {
        // Straight 2 km highway north.
        let mut straight = Vec::new();
        for i in 0..40 {
            straight.push((18.4000 + (i as f64) * 0.00045, 73.4000));
        }

        // Twisty 2 km switchback ghat road.
        let mut twisty = Vec::new();
        for i in 0..80 {
            let lat = 18.4000 + (i as f64) * 0.00022;
            let lon = 73.4000 + ((i as f64) * 0.48).sin() * 0.0012;
            twisty.push((lat, lon));
        }

        let m_straight = analyze_coords(&straight);
        let m_twisty = analyze_coords(&twisty);

        assert!(m_straight.flow_score <= 10, "straight score too high: {}", m_straight.flow_score);
        assert!(m_straight.straight_fraction > 0.7);
        assert!(m_twisty.flow_score >= 60, "twisty score too low: {}", m_twisty.flow_score);
        assert!(m_twisty.corner_count >= 5, "expected multiple corners, got {}", m_twisty.corner_count);
        assert!(m_twisty.flow_score > m_straight.flow_score);
    }
}
