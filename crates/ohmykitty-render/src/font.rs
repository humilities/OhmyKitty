//! Pure-Rust font collection with fast-path ASCII glyph table, cached ligature shaping
//! (`rustybuzz`), multi-font fallback (primary monospace + CJK), and rasterization (`swash`).

use std::collections::HashMap;

use swash::scale::{Render, ScaleContext, Source, StrikeWith};
use swash::zeno::Format;
use swash::{FontRef, Metrics};

/// Bundled JetBrainsMono Nerd Font Regular (SIL OFL 1.1) with ligatures + Powerline + icons.
pub const BUNDLED_JETBRAINS_MONO: &[u8] =
    include_bytes!("../assets/JetBrainsMonoNerdFont-Regular.ttf");

/// Cache key for the multi-font Glyph Atlas.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct GlyphKey {
    pub font_slot: u16,
    pub glyph_id: u16,
    pub size_px_x4: u16,
}

/// Cell metrics computed from the primary monospace font.
#[derive(Debug, Clone, Copy)]
pub struct FontMetrics {
    pub font_size: f32,
    pub cell_width: f32,
    pub cell_height: f32,
    pub baseline: f32,
}

/// Rasterized alpha mask for a single glyph.
pub struct RasterizedGlyph {
    pub width: u32,
    pub height: u32,
    pub left: i32,
    pub top: i32,
    pub data: Vec<u8>,
}

/// A shaped glyph positioned relative to a run's starting column.
#[derive(Debug, Clone, Copy)]
pub struct ShapedGlyph {
    pub font_slot: u16,
    pub glyph_id: u16,
    pub col_offset: usize,
    pub x_offset: f32,
    pub y_offset: f32,
}

struct FontEntry {
    data: Vec<u8>,
    index: u32,
}

/// Holds primary monospace font (slot 0) and fallback fonts (slots 1..N, e.g. CJK).
pub struct FontCollection {
    fonts: Vec<FontEntry>,
    scale_ctx: ScaleContext,
    metrics: FontMetrics,
    /// O(1) lookup table for printable ASCII codepoints 0..128 in the primary font.
    ascii_glyphs: [u16; 128],
    /// O(1) cache for resolved non-ASCII (CJK / symbol) characters -> `(font_slot, glyph_id)`.
    char_cache: HashMap<char, Option<(u16, u16)>>,
    /// Cache of `rustybuzz` shaped runs containing ligature candidates (cleared on font-size change).
    shape_cache: HashMap<String, Vec<ShapedGlyph>>,
}

impl FontCollection {
    /// Create a font collection from raw TTF/OTF/TTC byte buffers.
    /// `primary` is slot 0 (monospace/Nerd Font); `fallbacks` are slots 1..N (e.g. CJK).
    pub fn new(primary: Vec<u8>, fallbacks: Vec<Vec<u8>>, font_size: f32) -> Result<Self, String> {
        let mut fonts = Vec::with_capacity(1 + fallbacks.len());
        let primary_ref = FontRef::from_index(&primary, 0)
            .ok_or_else(|| "Failed to parse primary font".to_string())?;

        let mut ascii_glyphs = [0u16; 128];
        let charmap = primary_ref.charmap();
        for b in 32u8..127u8 {
            ascii_glyphs[b as usize] = charmap.map(b as char);
        }

        fonts.push(FontEntry {
            data: primary,
            index: 0,
        });
        for fb in fallbacks {
            if FontRef::from_index(&fb, 0).is_some() {
                fonts.push(FontEntry {
                    data: fb,
                    index: 0,
                });
            }
        }

        let metrics = compute_metrics(&fonts[0], font_size);
        Ok(Self {
            fonts,
            scale_ctx: ScaleContext::new(),
            metrics,
            ascii_glyphs,
            char_cache: HashMap::with_capacity(1024),
            shape_cache: HashMap::with_capacity(256),
        })
    }

    pub fn metrics(&self) -> FontMetrics {
        self.metrics
    }

    pub fn set_font_size(&mut self, font_size: f32) {
        let clamped = font_size.clamp(8.0, 72.0);
        if (clamped - self.metrics.font_size).abs() > 0.05 {
            self.metrics = compute_metrics(&self.fonts[0], clamped);
            self.shape_cache.clear();
        }
    }

    /// Fast O(1) ASCII glyph ID lookup in the primary font.
    #[inline]
    pub fn primary_ascii_glyph(&self, ch: char) -> u16 {
        let code = ch as u32;
        if code < 128 {
            self.ascii_glyphs[code as usize]
        } else {
            0
        }
    }

    /// Returns true only if `text` contains at least 2 adjacent operator/punctuation
    /// characters that could form a JetBrains Mono programming ligature (`->`, `=>`, `!=`, etc.).
    #[inline]
    pub fn may_contain_ligature(text: &str) -> bool {
        let mut prev_op = false;
        for b in text.bytes() {
            let is_op = matches!(
                b,
                b'-' | b'='
                    | b'<'
                    | b'>'
                    | b'!'
                    | b':'
                    | b'|'
                    | b'&'
                    | b'/'
                    | b'*'
                    | b'+'
                    | b'~'
                    | b'.'
                    | b'#'
                    | b'?'
                    | b'^'
                    | b'['
                    | b']'
                    | b'{'
                    | b'}'
                    | b'('
                    | b')'
            );
            if is_op && prev_op {
                return true;
            }
            prev_op = is_op;
        }
        false
    }

    /// Shape a contiguous ASCII run containing ligature candidates using `rustybuzz`,
    /// backed by an in-memory cache so scrolling never re-shapes identical runs.
    pub fn shape_primary_run_cached(&mut self, text: &str) -> &[ShapedGlyph] {
        if !self.shape_cache.contains_key(text) {
            if self.shape_cache.len() > 2048 {
                self.shape_cache.clear();
            }
            let shaped = self.shape_primary_run_uncached(text);
            self.shape_cache.insert(text.to_string(), shaped);
        }
        self.shape_cache.get(text).map(|v| v.as_slice()).unwrap_or(&[])
    }

    fn shape_primary_run_uncached(&self, text: &str) -> Vec<ShapedGlyph> {
        let entry = &self.fonts[0];
        let Some(face) = rustybuzz::Face::from_slice(&entry.data, entry.index) else {
            return Vec::new();
        };

        let mut buffer = rustybuzz::UnicodeBuffer::new();
        buffer.push_str(text);
        let output = rustybuzz::shape(&face, &[], buffer);

        let scale = self.metrics.font_size / face.units_per_em() as f32;
        let infos = output.glyph_infos();
        let positions = output.glyph_positions();

        let mut out = Vec::with_capacity(infos.len());
        let mut pen_x = 0.0f32;
        for (info, pos) in infos.iter().zip(positions.iter()) {
            let gid = info.glyph_id as u16;
            if gid != 0 {
                // `text` is pure ASCII so byte cluster offset == cell column offset!
                let col_offset = info.cluster as usize;
                let expected_x = col_offset as f32 * self.metrics.cell_width;
                let actual_x = pen_x + pos.x_offset as f32 * scale;
                out.push(ShapedGlyph {
                    font_slot: 0,
                    glyph_id: gid,
                    col_offset,
                    x_offset: actual_x - expected_x,
                    y_offset: pos.y_offset as f32 * scale,
                });
            }
            pen_x += pos.x_advance as f32 * scale;
        }
        out
    }

    /// Resolve a single non-ASCII character (e.g. CJK or box drawing) across primary & fallback fonts (cached).
    pub fn resolve_char(&mut self, ch: char) -> Option<(u16, u16)> {
        if let Some(&cached) = self.char_cache.get(&ch) {
            return cached;
        }
        let mut resolved = None;
        for (slot, entry) in self.fonts.iter().enumerate() {
            if let Some(font) = FontRef::from_index(&entry.data, entry.index as usize) {
                let gid = font.charmap().map(ch);
                if gid != 0 {
                    resolved = Some((slot as u16, gid));
                    break;
                }
            }
        }
        if self.char_cache.len() > 8192 {
            self.char_cache.clear();
        }
        self.char_cache.insert(ch, resolved);
        resolved
    }

    /// Rasterize a glyph into an 8-bit alpha mask.
    pub fn rasterize(&mut self, key: GlyphKey) -> Option<RasterizedGlyph> {
        let entry = self.fonts.get(key.font_slot as usize)?;
        let font = FontRef::from_index(&entry.data, entry.index as usize)?;
        let size_px = key.size_px_x4 as f32 / 4.0;

        let mut scaler = self
            .scale_ctx
            .builder(font)
            .size(size_px)
            .hint(true)
            .build();

        let image = Render::new(&[
            Source::ColorOutline(0),
            Source::ColorBitmap(StrikeWith::BestFit),
            Source::Outline,
        ])
        .format(Format::Alpha)
        .render(&mut scaler, key.glyph_id)?;

        Some(RasterizedGlyph {
            width: image.placement.width,
            height: image.placement.height,
            left: image.placement.left,
            top: image.placement.top,
            data: image.data,
        })
    }
}

fn compute_metrics(primary: &FontEntry, font_size: f32) -> FontMetrics {
    let font =
        FontRef::from_index(&primary.data, primary.index as usize).expect("validated primary font");
    let m: Metrics = font.metrics(&[]).scale(font_size);
    let glyph_metrics = font.glyph_metrics(&[]).scale(font_size);
    let m_gid = font.charmap().map('M');
    let advance = glyph_metrics.advance_width(m_gid);

    let cell_width = if advance > 1.0 {
        advance.round()
    } else {
        (font_size * 0.6).round()
    };
    let line_height = (m.ascent + m.descent + m.leading).ceil().max(font_size * 1.2);
    let cell_height = (line_height * 1.12).ceil();
    let baseline = (m.ascent + (cell_height - line_height) * 0.5).round();

    FontMetrics {
        font_size,
        cell_width,
        cell_height,
        baseline,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bundled_nerd_font_has_powerline_and_starship_icons() {
        let mut fc = FontCollection::new(BUNDLED_JETBRAINS_MONO.to_vec(), vec![], 36.0).unwrap();
        for (name, ch) in [
            ("left_pill", '\u{e0b6}'),
            ("right_pill", '\u{e0b4}'),
            ("cat", '\u{f011b}'),
            ("clock", '\u{f43a}'),
            ("chevron", '\u{276f}'),
            ("sub_arrow", '\u{f060d}'),
            ("dot", '\u{25cf}'),
        ] {
            assert!(
                fc.resolve_char(ch).is_some(),
                "Missing expected Nerd Font glyph: {name} (U+{:X})",
                ch as u32
            );
        }
    }
}
