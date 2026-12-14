//! Kitty Graphics Protocol (`ESC _ G <params> ; <base64> ESC \`) parser.
//!
//! Supports `a=T` (transmit & display), `a=d` (delete all), `f=24` (RGB), `f=32` (RGBA),
//! `f=100` (PNG), and multi-chunk (`m=1` / `m=0`) transfers.

use std::collections::HashMap;

use base64::Engine;

/// Decoded RGBA image placement anchored to terminal cell coordinates.
#[derive(Debug, Clone)]
pub struct InlineImage {
    pub id: u32,
    pub col: usize,
    pub row: usize,
    pub cols_span: usize,
    pub rows_span: usize,
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
}

#[derive(Default)]
struct ChunkAccumulator {
    params: HashMap<String, String>,
    payload: Vec<u8>,
    active: bool,
}

/// Stateful stream splitter that extracts Kitty Graphics APC sequences (`\x1b_G...\x1b\\`)
/// while forwarding all regular VT bytes untouched to `alacritty_terminal`.
pub struct KittyGraphicsParser {
    in_apc: bool,
    saw_esc: bool,
    apc_buf: Vec<u8>,
    chunk: ChunkAccumulator,
    next_id: u32,
    images: Vec<InlineImage>,
}

impl Default for KittyGraphicsParser {
    fn default() -> Self {
        Self::new()
    }
}

impl KittyGraphicsParser {
    pub fn new() -> Self {
        Self {
            in_apc: false,
            saw_esc: false,
            apc_buf: Vec::new(),
            chunk: ChunkAccumulator::default(),
            next_id: 1,
            images: Vec::new(),
        }
    }

    pub fn images(&self) -> &[InlineImage] {
        &self.images
    }

    pub fn clear(&mut self) {
        self.images.clear();
    }

    /// Filter incoming PTY bytes: extracts Kitty Graphics APC payloads and returns
    /// the remaining clean VT bytes to feed into `alacritty_terminal`.
    /// Returns `(clean_vt_bytes, graphics_changed)`.
    pub fn filter_bytes(
        &mut self,
        input: &[u8],
        cursor_col: usize,
        cursor_row: usize,
    ) -> (Vec<u8>, bool) {
        let mut vt_out = Vec::with_capacity(input.len());
        let mut changed = false;

        let mut i = 0;
        while i < input.len() {
            let b = input[i];
            if !self.in_apc {
                if b == 0x1b && i + 2 < input.len() && input[i + 1] == b'_' && input[i + 2] == b'G'
                {
                    self.in_apc = true;
                    self.saw_esc = false;
                    self.apc_buf.clear();
                    i += 3;
                    continue;
                }
                vt_out.push(b);
                i += 1;
            } else {
                if self.saw_esc {
                    if b == b'\\' {
                        // End of APC sequence (`ST`)
                        let raw = std::mem::take(&mut self.apc_buf);
                        if self.handle_apc_command(&raw, cursor_col, cursor_row) {
                            changed = true;
                        }
                        self.in_apc = false;
                        self.saw_esc = false;
                    } else {
                        self.apc_buf.push(0x1b);
                        self.apc_buf.push(b);
                        self.saw_esc = false;
                    }
                } else if b == 0x1b {
                    self.saw_esc = true;
                } else {
                    self.apc_buf.push(b);
                }
                i += 1;
            }
        }

        (vt_out, changed)
    }

    fn handle_apc_command(&mut self, raw: &[u8], cursor_col: usize, cursor_row: usize) -> bool {
        let split_pos = raw.iter().position(|&b| b == b';');
        let (header_bytes, payload_bytes) = match split_pos {
            Some(pos) => (&raw[..pos], &raw[pos + 1..]),
            None => (raw, &[][..]),
        };

        let header = String::from_utf8_lossy(header_bytes);
        let mut params = HashMap::new();
        for kv in header.split(',') {
            if let Some((k, v)) = kv.split_once('=') {
                params.insert(k.trim().to_string(), v.trim().to_string());
            }
        }

        if params.get("a").map(|s| s.as_str()) == Some("d") {
            self.images.clear();
            return true;
        }

        let more_chunks = params.get("m").map(|s| s.as_str()) == Some("1");
        if !self.chunk.active {
            self.chunk.params = params;
            self.chunk.payload.clear();
            self.chunk.active = true;
        }
        self.chunk.payload.extend_from_slice(payload_bytes);

        if more_chunks {
            return false;
        }

        let final_params = std::mem::take(&mut self.chunk.params);
        let final_payload = std::mem::take(&mut self.chunk.payload);
        self.chunk.active = false;

        let Ok(decoded) = base64::engine::general_purpose::STANDARD.decode(&final_payload) else {
            return false;
        };

        let format = final_params
            .get("f")
            .and_then(|s| s.parse::<u32>().ok())
            .unwrap_or(32);

        let (width, height, rgba) = match format {
            100 => match decode_png_rgba(&decoded) {
                Some(res) => res,
                None => return false,
            },
            24 => {
                let w = final_params
                    .get("s")
                    .and_then(|s| s.parse::<u32>().ok())
                    .unwrap_or(0);
                let h = final_params
                    .get("v")
                    .and_then(|s| s.parse::<u32>().ok())
                    .unwrap_or(0);
                if w == 0 || h == 0 || decoded.len() < (w * h * 3) as usize {
                    return false;
                }
                let mut out = Vec::with_capacity((w * h * 4) as usize);
                for rgb in decoded.chunks_exact(3).take((w * h) as usize) {
                    out.extend_from_slice(&[rgb[0], rgb[1], rgb[2], 255]);
                }
                (w, h, out)
            }
            _ => {
                let w = final_params
                    .get("s")
                    .and_then(|s| s.parse::<u32>().ok())
                    .unwrap_or(0);
                let h = final_params
                    .get("v")
                    .and_then(|s| s.parse::<u32>().ok())
                    .unwrap_or(0);
                if w == 0 || h == 0 || decoded.len() < (w * h * 4) as usize {
                    return false;
                }
                (w, h, decoded[..(w * h * 4) as usize].to_vec())
            }
        };

        let cols_span = final_params
            .get("c")
            .and_then(|s| s.parse::<usize>().ok())
            .unwrap_or(18)
            .max(1);
        let rows_span = final_params
            .get("r")
            .and_then(|s| s.parse::<usize>().ok())
            .unwrap_or(8)
            .max(1);

        let id = self.next_id;
        self.next_id = self.next_id.wrapping_add(1).max(1);

        // Keep at most 16 inline images in memory to bound mobile GPU RAM
        if self.images.len() >= 16 {
            self.images.remove(0);
        }
        self.images.push(InlineImage {
            id,
            col: cursor_col,
            row: cursor_row,
            cols_span,
            rows_span,
            width,
            height,
            rgba,
        });
        true
    }
}

fn decode_png_rgba(bytes: &[u8]) -> Option<(u32, u32, Vec<u8>)> {
    let mut decoder = png::Decoder::new(bytes);
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder.read_info().ok()?;
    let mut buf = vec![0u8; reader.output_buffer_size()];
    let info = reader.next_frame(&mut buf).ok()?;
    let raw = &buf[..info.buffer_size()];

    let rgba = match info.color_type {
        png::ColorType::Rgba => raw.to_vec(),
        png::ColorType::Rgb => {
            let mut out = Vec::with_capacity((info.width * info.height * 4) as usize);
            for rgb in raw.chunks_exact(3) {
                out.extend_from_slice(&[rgb[0], rgb[1], rgb[2], 255]);
            }
            out
        }
        png::ColorType::Grayscale => {
            let mut out = Vec::with_capacity((info.width * info.height * 4) as usize);
            for &g in raw {
                out.extend_from_slice(&[g, g, g, 255]);
            }
            out
        }
        png::ColorType::GrayscaleAlpha => {
            let mut out = Vec::with_capacity((info.width * info.height * 4) as usize);
            for ga in raw.chunks_exact(2) {
                out.extend_from_slice(&[ga[0], ga[0], ga[0], ga[1]]);
            }
            out
        }
        _ => return None,
    };
    Some((info.width, info.height, rgba))
}
