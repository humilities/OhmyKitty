//! GPU rendering pipeline: pure-Rust font shaping (`rustybuzz`), rasterization (`swash`),
//! multi-font fallback LRU Glyph Atlas, and OpenGL ES 3.0 instanced rendering (`glow`).

use glow::HasContext;
use ohmykitty_vt::GridSnapshot;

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
    pub cell_width: f32,
    pub cell_height: f32,
    pub baseline: f32,
}

/// Minimal OpenGL ES 3.0 / GL renderer skeleton.
pub struct GlRenderer {
    clear_color: [f32; 4],
}

impl GlRenderer {
    pub fn new() -> Self {
        // Catppuccin Mocha base (#1e1e2e)
        Self {
            clear_color: [0.117, 0.117, 0.180, 1.0],
        }
    }

    pub fn set_clear_color(&mut self, r: f32, g: f32, b: f32, a: f32) {
        self.clear_color = [r, g, b, a];
    }

    /// Smoke-test clear pass verifying GLES 3.0 context binding.
    ///
    /// # Safety
    /// Caller must ensure `gl` has a current OpenGL ES 3.0 / OpenGL context on this thread.
    pub unsafe fn render_frame(&self, gl: &glow::Context, _snapshot: Option<&GridSnapshot>) {
        unsafe {
            gl.clear_color(
                self.clear_color[0],
                self.clear_color[1],
                self.clear_color[2],
                self.clear_color[3],
            );
            gl.clear(glow::COLOR_BUFFER_BIT);
        }
    }

    /// Touch `rustybuzz` and `swash` symbols so cross-compilation verifies full linkage.
    pub fn verify_font_stack(font_bytes: &[u8]) -> bool {
        let rb_ok = rustybuzz::Face::from_slice(font_bytes, 0).is_some();
        let swash_ok = swash::FontRef::from_index(font_bytes, 0).is_some();
        rb_ok && swash_ok
    }
}

impl Default for GlRenderer {
    fn default() -> Self {
        Self::new()
    }
}
