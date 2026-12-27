/// Lossless compact binary track format (`.trk`) using zigzag + varint delta encoding.
pub const TRK_MAGIC: &[u8; 4] = b"CHIC";
pub const TRK_VERSION: u8 = 1;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TrackPoint {
    pub t_ms: u64,
    /// Latitude in micro-degrees (1e-6 deg, ~11 cm precision).
    pub lat_e6: i32,
    /// Longitude in micro-degrees.
    pub lon_e6: i32,
    /// Altitude in centimeters.
    pub alt_cm: i32,
    /// Speed in tenths of km/h (0.1 km/h).
    pub speed_d_kmh: i32,
    /// Lean angle in tenths of degree (0.1 deg, negative = left, positive = right).
    pub lean_d_deg: i32,
}

impl TrackPoint {
    pub const RAW_BYTES: usize = 8 + 4 * 5;
}

pub fn encode_track(points: &[TrackPoint]) -> Vec<u8> {
    let mut out = Vec::with_capacity(16 + points.len() * 8);
    out.extend_from_slice(TRK_MAGIC);
    out.push(TRK_VERSION);
    write_uvarint(&mut out, points.len() as u64);

    let mut prev_t: u64 = 0;
    let mut prev_lat: i64 = 0;
    let mut prev_lon: i64 = 0;
    let mut prev_alt: i64 = 0;
    let mut prev_spd: i64 = 0;
    let mut prev_lean: i64 = 0;

    for p in points {
        let dt = p.t_ms.wrapping_sub(prev_t);
        write_uvarint(&mut out, dt);
        write_svarint(&mut out, p.lat_e6 as i64 - prev_lat);
        write_svarint(&mut out, p.lon_e6 as i64 - prev_lon);
        write_svarint(&mut out, p.alt_cm as i64 - prev_alt);
        write_svarint(&mut out, p.speed_d_kmh as i64 - prev_spd);
        write_svarint(&mut out, p.lean_d_deg as i64 - prev_lean);

        prev_t = p.t_ms;
        prev_lat = p.lat_e6 as i64;
        prev_lon = p.lon_e6 as i64;
        prev_alt = p.alt_cm as i64;
        prev_spd = p.speed_d_kmh as i64;
        prev_lean = p.lean_d_deg as i64;
    }

    out
}

pub fn decode_track(bytes: &[u8]) -> Result<Vec<TrackPoint>, &'static str> {
    if bytes.len() < 6 || &bytes[0..4] != TRK_MAGIC {
        return Err("invalid trk magic");
    }
    if bytes[4] != TRK_VERSION {
        return Err("unsupported trk version");
    }
    let mut cursor = 5;
    let count = read_uvarint(bytes, &mut cursor)? as usize;
    if count > 5_000_000 {
        return Err("trk point count out of range");
    }

    let mut points = Vec::with_capacity(count.min(65_536));
    let mut prev_t: u64 = 0;
    let mut prev_lat: i64 = 0;
    let mut prev_lon: i64 = 0;
    let mut prev_alt: i64 = 0;
    let mut prev_spd: i64 = 0;
    let mut prev_lean: i64 = 0;

    for _ in 0..count {
        let dt = read_uvarint(bytes, &mut cursor)?;
        prev_t = prev_t.wrapping_add(dt);
        prev_lat += read_svarint(bytes, &mut cursor)?;
        prev_lon += read_svarint(bytes, &mut cursor)?;
        prev_alt += read_svarint(bytes, &mut cursor)?;
        prev_spd += read_svarint(bytes, &mut cursor)?;
        prev_lean += read_svarint(bytes, &mut cursor)?;

        points.push(TrackPoint {
            t_ms: prev_t,
            lat_e6: prev_lat as i32,
            lon_e6: prev_lon as i32,
            alt_cm: prev_alt as i32,
            speed_d_kmh: prev_spd as i32,
            lean_d_deg: prev_lean as i32,
        });
    }

    Ok(points)
}

fn write_uvarint(buf: &mut Vec<u8>, mut v: u64) {
    while v >= 0x80 {
        buf.push(((v as u8) & 0x7f) | 0x80);
        v >>= 7;
    }
    buf.push(v as u8);
}

fn write_svarint(buf: &mut Vec<u8>, v: i64) {
    let zigzag = ((v << 1) ^ (v >> 63)) as u64;
    write_uvarint(buf, zigzag);
}

fn read_uvarint(buf: &[u8], cursor: &mut usize) -> Result<u64, &'static str> {
    let mut result: u64 = 0;
    let mut shift = 0;
    loop {
        if *cursor >= buf.len() {
            return Err("truncated varint");
        }
        let b = buf[*cursor];
        *cursor += 1;
        result |= ((b & 0x7f) as u64) << shift;
        if b & 0x80 == 0 {
            return Ok(result);
        }
        shift += 7;
        if shift >= 64 {
            return Err("varint overflow");
        }
    }
}

fn read_svarint(buf: &[u8], cursor: &mut usize) -> Result<i64, &'static str> {
    let z = read_uvarint(buf, cursor)?;
    Ok(((z >> 1) as i64) ^ -((z & 1) as i64))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trips_and_compresses_smooth_ride() {
        let mut pts = Vec::with_capacity(600);
        for i in 0..600 {
            pts.push(TrackPoint {
                t_ms: 1_735_000_000_000 + i * 1000,
                lat_e6: 18_445_500 + (i as i32) * 14,
                lon_e6: 73_428_200 + (i as i32) * 9,
                alt_cm: 62_000 + (i as i32) * 3,
                speed_d_kmh: 580 + ((i % 10) as i32),
                lean_d_deg: ((i as f64 * 0.1).sin() * 240.0) as i32,
            });
        }
        let encoded = encode_track(&pts);
        let decoded = decode_track(&encoded).expect("decode should succeed");
        assert_eq!(pts, decoded);

        let raw_bytes = pts.len() * TrackPoint::RAW_BYTES;
        assert!(encoded.len() < raw_bytes / 2, "expected >2x compression");
    }
}
