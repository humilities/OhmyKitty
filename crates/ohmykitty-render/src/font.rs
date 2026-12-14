//! Pure-Rust font collection with ligature shaping (`rustybuzz`),
//! multi-font fallback (primary monospace + CJK), and rasterization (`swash`).

use swash::scale::{Render, ScaleContext, Source, StrikeWith};
use swash::zeno::Format;
use swash::{FontRef, Metrics};

/// Bundled JetBrains Mono Regular (SIL OFL 1.1) for pixel-identical monospace & ligatures.
pub const BUNDLED_JETBRAINS_MONO: &[u8] = include_bytes!("../assets/JetBrainsMono-Regular.ttf");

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

/// A shaped glyph positioned in terminal cell coordinates.
#[derive(Debug, Clone, Copy)]
pub struct ShapedGlyph {
    pub font_slot: u16,
    pub glyph_id: u16,
    pub col_start: usize,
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
}

impl FontCollection {
    /// Create a font collection from raw TTF/OTF/TTC byte buffers.
    /// `primary` is slot 0 (monospace/Nerd Font); `fallbacks` are slots 1..N (e.g. CJK).
    pub fn new(primary: Vec<u8>, fallbacks: Vec<Vec<u8>>, font_size: f32) -> Result<Self, String> {
        let mut fonts = Vec::with_capacity(1 + fallbacks.len());
        if FontRef::from_index(&primary, 0).is_none() {
            return Err("Failed to parse primary font".to_string());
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
        })
    }

    pub fn metrics(&self) -> FontMetrics {
        self.metrics
    }

    pub fn set_font_size(&mut self, font_size: f32) {
        let clamped = font_size.clamp(8.0, 72.0);
        self.metrics = compute_metrics(&self.fonts[0], clamped);
    }

    /// Shape a contiguous run of ASCII/programming characters using the primary font
    /// so programming ligatures (`->`, `=>`, `!=`, `===`, `<=`, `>=`, `::`) are preserved.
    pub fn shape_primary_run(&self, text: &str, start_col: usize) -> Vec<ShapedGlyph> {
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

        // Map byte offsets in `text` back to cell column offsets.
        let mut byte_to_col = Vec::with_capacity(text.len() + 1);
        let mut col_idx = 0usize;
        for ch in text.chars() {
            for _ in 0..ch.len_utf8() {
                byte_to_col.push(col_idx);
            }
            col_idx += 1;
        }
        byte_to_col.push(col_idx);

        let mut out = Vec::with_capacity(infos.len());
        let mut pen_x = 0.0f32;
        for (info, pos) in infos.iter().zip(positions.iter()) {
            let gid = info.glyph_id as u16;
            if gid != 0 {
                let cluster_col = byte_to_col
                    .get(info.cluster as usize)
                    .copied()
                    .unwrap_or(0);
                let expected_x = cluster_col as f32 * self.metrics.cell_width;
                let actual_x = pen_x + pos.x_offset as f32 * scale;
                out.push(ShapedGlyph {
                    font_slot: 0,
                    glyph_id: gid,
                    col_start: start_col + cluster_col,
                    x_offset: actual_x - expected_x,
                    y_offset: pos.y_offset as f32 * scale,
                });
            }
            pen_x += pos.x_advance as f32 * scale;
        }
        out
    }

    /// Resolve a single character (e.g. CJK or symbol) across primary and fallback fonts.
    pub fn resolve_char(&self, ch: char) -> Option<(u16, u16)> {
        for (slot, entry) in self.fonts.iter().enumerate() {
            if let Some(font) = FontRef::from_index(&entry.data, entry.index as usize) {
                let gid = font.charmap().map(ch);
                if gid != 0 {
                    return Some((slot as u16, gid));
                }
            }
        }
        None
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
    let font = FontRef::from_index(&primary.data, primary.index as usize).expect("validated primary font");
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
