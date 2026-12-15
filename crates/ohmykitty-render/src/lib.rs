//! GPU rendering pipeline: pure-Rust font shaping (`rustybuzz`), rasterization (`swash`),
//! multi-font fallback Glyph Atlas, and OpenGL ES 3.0 / OpenGL 3.3 instanced rendering (`glow`).

pub mod atlas;
pub mod font;

use std::collections::HashMap;

use bytemuck::{Pod, Zeroable};
use glow::HasContext;
use ohmykitty_vt::GridSnapshot;

pub use atlas::GlyphAtlas;
pub use font::{BUNDLED_JETBRAINS_MONO, FontCollection, FontMetrics, GlyphKey};

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct BgInstance {
    rect: [f32; 4],  // x, y, w, h in pixels
    color: [f32; 4], // r, g, b, a
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct GlyphInstance {
    rect: [f32; 4],  // x, y, w, h in pixels
    uv: [f32; 4],    // u0, v0, u1, v1
    color: [f32; 4], // r, g, b, a
}

struct GlPipeline {
    bg_program: glow::Program,
    bg_vao: glow::VertexArray,
    bg_vbo: glow::Buffer,
    bg_u_viewport: Option<glow::UniformLocation>,

    glyph_program: glow::Program,
    glyph_vao: glow::VertexArray,
    glyph_vbo: glow::Buffer,
    glyph_u_viewport: Option<glow::UniformLocation>,
    glyph_u_atlas: Option<glow::UniformLocation>,

    img_program: glow::Program,
    img_vao: glow::VertexArray,
    img_vbo: glow::Buffer,
    img_u_viewport: Option<glow::UniformLocation>,
    img_u_tex: Option<glow::UniformLocation>,
    image_textures: HashMap<u32, glow::Texture>,

    atlas: GlyphAtlas,
}

/// Cross-platform OpenGL ES 3.0 / OpenGL 3.3 Core instanced terminal renderer.
pub struct GlRenderer {
    clear_color: [f32; 4],
    padding_px: f32,
    pipeline: Option<GlPipeline>,
    bg_instances: Vec<BgInstance>,
    glyph_instances: Vec<GlyphInstance>,
    grid_index_buf: Vec<Option<usize>>,
    run_text_buf: String,
    shaped_scratch: Vec<font::ShapedGlyph>,
}

impl GlRenderer {
    pub fn new() -> Self {
        // Catppuccin Mocha base (#1e1e2e)
        Self {
            clear_color: [0.117, 0.117, 0.180, 1.0],
            padding_px: 12.0,
            pipeline: None,
            bg_instances: Vec::with_capacity(4096),
            glyph_instances: Vec::with_capacity(4096),
            grid_index_buf: Vec::with_capacity(4096),
            run_text_buf: String::with_capacity(256),
            shaped_scratch: Vec::with_capacity(256),
        }
    }

    pub fn padding_px(&self) -> f32 {
        self.padding_px
    }

    pub fn set_clear_color(&mut self, r: f32, g: f32, b: f32, a: f32) {
        self.clear_color = [r, g, b, a];
    }

    /// Initialize GPU shaders, VAOs, VBOs, and Glyph Atlas on the active GL context.
    ///
    /// # Safety
    /// Requires a current OpenGL ES 3.0 or OpenGL 3.3+ context.
    pub unsafe fn init_gl(&mut self, gl: &glow::Context) -> Result<(), String> {
        let is_es = gl.version().is_embedded;
        let header = if is_es {
            "#version 300 es\nprecision mediump float;\n"
        } else {
            "#version 330 core\n"
        };

        let bg_vs = format!("{header}{BG_VERT_BODY}");
        let bg_fs = format!("{header}{BG_FRAG_BODY}");
        let glyph_vs = format!("{header}{GLYPH_VERT_BODY}");
        let glyph_fs = format!("{header}{GLYPH_FRAG_BODY}");
        let img_vs = format!("{header}{IMG_VERT_BODY}");
        let img_fs = format!("{header}{IMG_FRAG_BODY}");

        unsafe {
            let bg_program = compile_program(gl, &bg_vs, &bg_fs)?;
            let glyph_program = compile_program(gl, &glyph_vs, &glyph_fs)?;
            let img_program = compile_program(gl, &img_vs, &img_fs)?;

            let bg_vao = gl.create_vertex_array()?;
            let bg_vbo = gl.create_buffer()?;
            gl.bind_vertex_array(Some(bg_vao));
            gl.bind_buffer(glow::ARRAY_BUFFER, Some(bg_vbo));
            let bg_stride = std::mem::size_of::<BgInstance>() as i32;
            gl.enable_vertex_attrib_array(0);
            gl.vertex_attrib_pointer_f32(0, 4, glow::FLOAT, false, bg_stride, 0);
            gl.vertex_attrib_divisor(0, 1);
            gl.enable_vertex_attrib_array(1);
            gl.vertex_attrib_pointer_f32(1, 4, glow::FLOAT, false, bg_stride, 16);
            gl.vertex_attrib_divisor(1, 1);

            let glyph_vao = gl.create_vertex_array()?;
            let glyph_vbo = gl.create_buffer()?;
            gl.bind_vertex_array(Some(glyph_vao));
            gl.bind_buffer(glow::ARRAY_BUFFER, Some(glyph_vbo));
            let glyph_stride = std::mem::size_of::<GlyphInstance>() as i32;
            gl.enable_vertex_attrib_array(0);
            gl.vertex_attrib_pointer_f32(0, 4, glow::FLOAT, false, glyph_stride, 0);
            gl.vertex_attrib_divisor(0, 1);
            gl.enable_vertex_attrib_array(1);
            gl.vertex_attrib_pointer_f32(1, 4, glow::FLOAT, false, glyph_stride, 16);
            gl.vertex_attrib_divisor(1, 1);
            gl.enable_vertex_attrib_array(2);
            gl.vertex_attrib_pointer_f32(2, 4, glow::FLOAT, false, glyph_stride, 32);
            gl.vertex_attrib_divisor(2, 1);

            let img_vao = gl.create_vertex_array()?;
            let img_vbo = gl.create_buffer()?;
            gl.bind_vertex_array(Some(img_vao));
            gl.bind_buffer(glow::ARRAY_BUFFER, Some(img_vbo));
            gl.enable_vertex_attrib_array(0);
            gl.vertex_attrib_pointer_f32(0, 4, glow::FLOAT, false, 16, 0);
            gl.vertex_attrib_divisor(0, 1);

            gl.bind_vertex_array(None);
            gl.bind_buffer(glow::ARRAY_BUFFER, None);

            let atlas = GlyphAtlas::new(gl)?;

            self.pipeline = Some(GlPipeline {
                bg_u_viewport: gl.get_uniform_location(bg_program, "u_viewport"),
                bg_program,
                bg_vao,
                bg_vbo,
                glyph_u_viewport: gl.get_uniform_location(glyph_program, "u_viewport"),
                glyph_u_atlas: gl.get_uniform_location(glyph_program, "u_atlas"),
                glyph_program,
                glyph_vao,
                glyph_vbo,
                img_u_viewport: gl.get_uniform_location(img_program, "u_viewport"),
                img_u_tex: gl.get_uniform_location(img_program, "u_tex"),
                img_program,
                img_vao,
                img_vbo,
                image_textures: HashMap::new(),
                atlas,
            });
        }

        Ok(())
    }

    /// Compute how many columns & rows fit in a viewport of `(width_px, height_px)`.
    pub fn grid_size_for_viewport(
        &self,
        width_px: u32,
        height_px: u32,
        metrics: FontMetrics,
    ) -> (usize, usize) {
        let usable_w = (width_px as f32 - self.padding_px * 2.0).max(metrics.cell_width);
        let usable_h = (height_px as f32 - self.padding_px * 2.0).max(metrics.cell_height);
        let cols = (usable_w / metrics.cell_width).floor().max(1.0) as usize;
        let rows = (usable_h / metrics.cell_height).floor().max(1.0) as usize;
        (cols, rows)
    }

    /// Render a full terminal frame covering `(0, 0, viewport_w, viewport_h)`.
    ///
    /// # Safety
    /// Caller must ensure `gl` has a current OpenGL ES 3.0 / OpenGL 3.3+ context.
    pub unsafe fn render_grid(
        &mut self,
        gl: &glow::Context,
        viewport_w: u32,
        viewport_h: u32,
        snapshot: &GridSnapshot,
        fonts: &mut FontCollection,
    ) {
        unsafe {
            self.render_grid_in_rect(
                gl,
                0,
                0,
                viewport_w,
                viewport_h,
                viewport_h,
                snapshot,
                fonts,
                false,
            );
        }
    }

    /// Render a terminal pane inside a top-left pixel sub-rectangle `(rect_x, rect_y, rect_w, rect_h)`
    /// of a surface of height `total_h` (supports Kitty Split Panes & GPU selection highlights).
    ///
    /// # Safety
    /// Caller must ensure `gl` has a current OpenGL ES 3.0 / OpenGL 3.3+ context.
    #[allow(clippy::too_many_arguments)]
    pub unsafe fn render_grid_in_rect(
        &mut self,
        gl: &glow::Context,
        rect_x: u32,
        rect_y: u32,
        rect_w: u32,
        rect_h: u32,
        total_h: u32,
        snapshot: &GridSnapshot,
        fonts: &mut FontCollection,
        draw_focus_border: bool,
    ) {
        let viewport_w = rect_w.max(1);
        let viewport_h = rect_h.max(1);
        let gl_y = total_h.saturating_sub(rect_y.saturating_add(viewport_h)) as i32;

        let bg_rgb = snapshot.palette.background;
        self.clear_color = bg_rgb.to_rgba_f32(1.0);

        unsafe {
            gl.enable(glow::SCISSOR_TEST);
            gl.scissor(rect_x as i32, gl_y, viewport_w as i32, viewport_h as i32);
            gl.viewport(rect_x as i32, gl_y, viewport_w as i32, viewport_h as i32);
            gl.clear_color(
                self.clear_color[0],
                self.clear_color[1],
                self.clear_color[2],
                self.clear_color[3],
            );
            gl.clear(glow::COLOR_BUFFER_BIT);
        }

        let Some(pipe) = self.pipeline.as_mut() else {
            return;
        };

        let metrics = fonts.metrics();
        let size_px_x4 = (metrics.font_size * 4.0).round() as u16;
        let pad = self.padding_px;

        self.bg_instances.clear();
        self.glyph_instances.clear();

        // Reuse flat grid lookup buffer (zero heap allocations per frame!)
        let rows = snapshot.size.rows;
        let cols = snapshot.size.cols;
        let total = rows * cols;
        self.grid_index_buf.clear();
        self.grid_index_buf.resize(total, None);
        for (idx, cell) in snapshot.cells.iter().enumerate() {
            if cell.row < rows && cell.col < cols {
                self.grid_index_buf[cell.row * cols + cell.col] = Some(idx);
            }
        }

        for row in 0..rows {
            let row_base = row * cols;
            let y = pad + row as f32 * metrics.cell_height;
            let mut col = 0usize;

            while col < cols {
                let Some(cell_idx) = self.grid_index_buf[row_base + col] else {
                    col += 1;
                    continue;
                };
                let cell = &snapshot.cells[cell_idx];

                // Draw non-default background quad.
                if cell.bg != bg_rgb && !cell.wide_spacer {
                    let span = if cell.wide { 2.0 } else { 1.0 };
                    self.bg_instances.push(BgInstance {
                        rect: [
                            pad + col as f32 * metrics.cell_width,
                            y,
                            metrics.cell_width * span,
                            metrics.cell_height,
                        ],
                        color: cell.bg.to_rgba_f32(1.0),
                    });
                }

                if cell.wide_spacer || cell.ch == ' ' || cell.ch == '\0' {
                    col += 1;
                    continue;
                }

                // Batch contiguous printable ASCII cells with identical fg color.
                if cell.ch.is_ascii_graphic() && !cell.wide {
                    let run_start = col;
                    let run_fg = cell.fg;
                    self.run_text_buf.clear();
                    while col < cols {
                        let Some(next_idx) = self.grid_index_buf[row_base + col] else {
                            break;
                        };
                        let next = &snapshot.cells[next_idx];
                        if !next.ch.is_ascii_graphic() || next.wide || next.fg != run_fg {
                            break;
                        }
                        if next.bg != bg_rgb && col > run_start {
                            self.bg_instances.push(BgInstance {
                                rect: [
                                    pad + col as f32 * metrics.cell_width,
                                    y,
                                    metrics.cell_width,
                                    metrics.cell_height,
                                ],
                                color: next.bg.to_rgba_f32(1.0),
                            });
                        }
                        self.run_text_buf.push(next.ch);
                        col += 1;
                    }

                    let fg_rgba = run_fg.to_rgba_f32(1.0);
                    if FontCollection::may_contain_ligature(&self.run_text_buf) {
                        // Cached rustybuzz shaping for programming ligatures
                        self.shaped_scratch.clear();
                        self.shaped_scratch
                            .extend_from_slice(fonts.shape_primary_run_cached(&self.run_text_buf));
                        for sg in &self.shaped_scratch {
                            let key = GlyphKey {
                                font_slot: sg.font_slot,
                                glyph_id: sg.glyph_id,
                                size_px_x4,
                            };
                            if let Some(entry) = unsafe { pipe.atlas.get_or_insert(gl, fonts, key) }
                            {
                                if entry.width > 0.0 && entry.height > 0.0 {
                                    let gx = pad
                                        + (run_start + sg.col_offset) as f32 * metrics.cell_width
                                        + sg.x_offset
                                        + entry.left;
                                    let gy = y + metrics.baseline - entry.top - sg.y_offset;
                                    self.glyph_instances.push(GlyphInstance {
                                        rect: [gx, gy, entry.width, entry.height],
                                        uv: [entry.u0, entry.v0, entry.u1, entry.v1],
                                        color: fg_rgba,
                                    });
                                }
                            }
                        }
                    } else {
                        // O(1) zero-shaping fast path for regular ASCII text!
                        for (offset, ch) in self.run_text_buf.bytes().enumerate() {
                            let gid = fonts.primary_ascii_glyph(ch as char);
                            if gid == 0 {
                                continue;
                            }
                            let key = GlyphKey {
                                font_slot: 0,
                                glyph_id: gid,
                                size_px_x4,
                            };
                            if let Some(entry) = unsafe { pipe.atlas.get_or_insert(gl, fonts, key) }
                            {
                                if entry.width > 0.0 && entry.height > 0.0 {
                                    let gx = pad
                                        + (run_start + offset) as f32 * metrics.cell_width
                                        + entry.left;
                                    let gy = y + metrics.baseline - entry.top;
                                    self.glyph_instances.push(GlyphInstance {
                                        rect: [gx, gy, entry.width, entry.height],
                                        uv: [entry.u0, entry.v0, entry.u1, entry.v1],
                                        color: fg_rgba,
                                    });
                                }
                            }
                        }
                    }
                } else {
                    // Non-ASCII (CJK, box drawing, symbols, emoji) -> cached font fallback chain.
                    if let Some((font_slot, glyph_id)) = fonts.resolve_char(cell.ch) {
                        let key = GlyphKey {
                            font_slot,
                            glyph_id,
                            size_px_x4,
                        };
                        if let Some(entry) = unsafe { pipe.atlas.get_or_insert(gl, fonts, key) } {
                            if entry.width > 0.0 && entry.height > 0.0 {
                                let is_powerline_cap = matches!(
                                    cell.ch,
                                    '\u{e0b0}'..='\u{e0b7}'
                                );
                                if is_powerline_cap {
                                    // Flush-fit Powerline triangles & rounded pill caps ( )
                                    // seamlessly to exact cell_height so pill edges have zero stair-steps!
                                    let gx = pad + col as f32 * metrics.cell_width;
                                    self.glyph_instances.push(GlyphInstance {
                                        rect: [gx, y, metrics.cell_width, metrics.cell_height],
                                        uv: [entry.u0, entry.v0, entry.u1, entry.v1],
                                        color: cell.fg.to_rgba_f32(1.0),
                                    });
                                } else {
                                    let gx = if cell.wide {
                                        let slot_w = metrics.cell_width * 2.0;
                                        pad + col as f32 * metrics.cell_width
                                            + ((slot_w - entry.width) * 0.5).max(0.0)
                                    } else {
                                        pad + col as f32 * metrics.cell_width + entry.left
                                    };
                                    let gy = y + metrics.baseline - entry.top;
                                    self.glyph_instances.push(GlyphInstance {
                                        rect: [gx, gy, entry.width, entry.height],
                                        uv: [entry.u0, entry.v0, entry.u1, entry.v1],
                                        color: cell.fg.to_rgba_f32(1.0),
                                    });
                                }
                            }
                        }
                    }
                    col += 1;
                }
            }
        }

        // Draw Kitty-style GPU Marker highlight quads (case-insensitive pattern matches)
        if !snapshot.markers.is_empty() {
            const MARKER_PALETTE: [[f32; 4]; 4] = [
                [0.980, 0.702, 0.529, 0.36], // Peach (e.g. ERROR)
                [0.976, 0.886, 0.686, 0.32], // Yellow (e.g. WARN)
                [0.580, 0.886, 0.835, 0.30], // Teal
                [0.961, 0.761, 0.906, 0.32], // Pink
            ];
            let lower_markers: Vec<Vec<char>> = snapshot
                .markers
                .iter()
                .map(|m| m.chars().flat_map(|c| c.to_lowercase()).collect())
                .filter(|v: &Vec<char>| !v.is_empty())
                .collect();

            let mut row_chars: Vec<char> = Vec::with_capacity(cols);
            for r in 0..rows {
                row_chars.clear();
                for c in 0..cols {
                    let ch = self.grid_index_buf[r * cols + c]
                        .map(|idx| snapshot.cells[idx].ch)
                        .unwrap_or(' ');
                    row_chars.push(ch.to_ascii_lowercase());
                }
                for (m_idx, pat) in lower_markers.iter().enumerate() {
                    let plen = pat.len();
                    if plen == 0 || plen > cols {
                        continue;
                    }
                    let color = MARKER_PALETTE[m_idx % MARKER_PALETTE.len()];
                    let mut c = 0usize;
                    while c + plen <= cols {
                        if row_chars[c..c + plen] == pat[..] {
                            self.bg_instances.push(BgInstance {
                                rect: [
                                    pad + c as f32 * metrics.cell_width,
                                    pad + r as f32 * metrics.cell_height,
                                    metrics.cell_width * plen as f32,
                                    metrics.cell_height,
                                ],
                                color,
                            });
                            c += plen;
                        } else {
                            c += 1;
                        }
                    }
                }
            }
        }

        // Independent GPU layer for scrollback search matches (never collides with user Markers):
        // Ordinary matches = translucent yellow; current active match = high-contrast orange.
        if !snapshot.search_highlights.is_empty() {
            for span in &snapshot.search_highlights {
                if span.row >= rows || span.col_start >= cols {
                    continue;
                }
                let col_end = span.col_end.min(cols - 1);
                if col_end < span.col_start {
                    continue;
                }
                let span_cols = (col_end - span.col_start + 1) as f32;
                let color = if span.is_current {
                    [0.980, 0.702, 0.529, 0.72] // High-contrast Catppuccin Peach/Orange
                } else {
                    [0.976, 0.886, 0.686, 0.34] // Translucent Catppuccin Yellow
                };
                self.bg_instances.push(BgInstance {
                    rect: [
                        pad + span.col_start as f32 * metrics.cell_width,
                        pad + span.row as f32 * metrics.cell_height,
                        metrics.cell_width * span_cols,
                        metrics.cell_height,
                    ],
                    color,
                });
            }
        }

        // Draw translucent selection highlight quads for free-selection copy
        if let Some(sel) = snapshot.selection {
            for r in 0..rows {
                for c in 0..cols {
                    if sel.contains(c, r) {
                        self.bg_instances.push(BgInstance {
                            rect: [
                                pad + c as f32 * metrics.cell_width,
                                pad + r as f32 * metrics.cell_height,
                                metrics.cell_width,
                                metrics.cell_height,
                            ],
                            color: [0.537, 0.706, 0.980, 0.36],
                        });
                    }
                }
            }
        }

        // Draw subtle top accent bar on focused pane in Split View
        if draw_focus_border {
            self.bg_instances.push(BgInstance {
                rect: [0.0, 0.0, viewport_w as f32, 3.0],
                color: [0.537, 0.706, 0.980, 0.85],
            });
        }

        // Draw Kitty-style block cursor (semi-transparent rosewater).
        if snapshot.cursor_row < rows && snapshot.cursor_col < cols {
            self.bg_instances.push(BgInstance {
                rect: [
                    pad + snapshot.cursor_col as f32 * metrics.cell_width,
                    pad + snapshot.cursor_row as f32 * metrics.cell_height,
                    metrics.cell_width,
                    metrics.cell_height,
                ],
                color: snapshot.palette.cursor.to_rgba_f32(0.55),
            });
        }

        unsafe {
            gl.enable(glow::BLEND);
            gl.blend_func(glow::SRC_ALPHA, glow::ONE_MINUS_SRC_ALPHA);

            // Pass 1: Backgrounds & Cursor
            if !self.bg_instances.is_empty() {
                gl.use_program(Some(pipe.bg_program));
                gl.uniform_2_f32(
                    pipe.bg_u_viewport.as_ref(),
                    viewport_w as f32,
                    viewport_h as f32,
                );
                gl.bind_vertex_array(Some(pipe.bg_vao));
                gl.bind_buffer(glow::ARRAY_BUFFER, Some(pipe.bg_vbo));
                gl.buffer_data_u8_slice(
                    glow::ARRAY_BUFFER,
                    bytemuck::cast_slice(&self.bg_instances),
                    glow::STREAM_DRAW,
                );
                gl.draw_arrays_instanced(
                    glow::TRIANGLE_STRIP,
                    0,
                    4,
                    self.bg_instances.len() as i32,
                );
            }

            // Pass 2: Glyphs (Single Draw Call)
            if !self.glyph_instances.is_empty() {
                gl.use_program(Some(pipe.glyph_program));
                gl.uniform_2_f32(
                    pipe.glyph_u_viewport.as_ref(),
                    viewport_w as f32,
                    viewport_h as f32,
                );
                gl.active_texture(glow::TEXTURE0);
                gl.bind_texture(glow::TEXTURE_2D, Some(pipe.atlas.texture()));
                gl.uniform_1_i32(pipe.glyph_u_atlas.as_ref(), 0);

                gl.bind_vertex_array(Some(pipe.glyph_vao));
                gl.bind_buffer(glow::ARRAY_BUFFER, Some(pipe.glyph_vbo));
                gl.buffer_data_u8_slice(
                    glow::ARRAY_BUFFER,
                    bytemuck::cast_slice(&self.glyph_instances),
                    glow::STREAM_DRAW,
                );
                gl.draw_arrays_instanced(
                    glow::TRIANGLE_STRIP,
                    0,
                    4,
                    self.glyph_instances.len() as i32,
                );
            }

            // Pass 3: Kitty Graphics Protocol Inline Images (RGBA8 textures)
            if !snapshot.images.is_empty() {
                gl.use_program(Some(pipe.img_program));
                gl.uniform_2_f32(
                    pipe.img_u_viewport.as_ref(),
                    viewport_w as f32,
                    viewport_h as f32,
                );
                gl.uniform_1_i32(pipe.img_u_tex.as_ref(), 0);
                gl.bind_vertex_array(Some(pipe.img_vao));
                gl.bind_buffer(glow::ARRAY_BUFFER, Some(pipe.img_vbo));

                for img in &snapshot.images {
                    let tex = if let Some(&existing) = pipe.image_textures.get(&img.id) {
                        existing
                    } else if let Ok(created) = gl.create_texture() {
                        gl.bind_texture(glow::TEXTURE_2D, Some(created));
                        gl.pixel_store_i32(glow::UNPACK_ALIGNMENT, 1);
                        gl.tex_parameter_i32(
                            glow::TEXTURE_2D,
                            glow::TEXTURE_MIN_FILTER,
                            glow::LINEAR as i32,
                        );
                        gl.tex_parameter_i32(
                            glow::TEXTURE_2D,
                            glow::TEXTURE_MAG_FILTER,
                            glow::LINEAR as i32,
                        );
                        gl.tex_parameter_i32(
                            glow::TEXTURE_2D,
                            glow::TEXTURE_WRAP_S,
                            glow::CLAMP_TO_EDGE as i32,
                        );
                        gl.tex_parameter_i32(
                            glow::TEXTURE_2D,
                            glow::TEXTURE_WRAP_T,
                            glow::CLAMP_TO_EDGE as i32,
                        );
                        gl.tex_image_2d(
                            glow::TEXTURE_2D,
                            0,
                            glow::RGBA as i32,
                            img.width as i32,
                            img.height as i32,
                            0,
                            glow::RGBA,
                            glow::UNSIGNED_BYTE,
                            glow::PixelUnpackData::Slice(Some(&img.rgba)),
                        );
                        pipe.image_textures.insert(img.id, created);
                        created
                    } else {
                        continue;
                    };

                    let rect: [f32; 4] = [
                        pad + img.col as f32 * metrics.cell_width,
                        pad + img.row as f32 * metrics.cell_height,
                        img.cols_span as f32 * metrics.cell_width,
                        img.rows_span as f32 * metrics.cell_height,
                    ];
                    gl.active_texture(glow::TEXTURE0);
                    gl.bind_texture(glow::TEXTURE_2D, Some(tex));
                    gl.buffer_data_u8_slice(
                        glow::ARRAY_BUFFER,
                        bytemuck::cast_slice(&rect),
                        glow::STREAM_DRAW,
                    );
                    gl.draw_arrays_instanced(glow::TRIANGLE_STRIP, 0, 4, 1);
                }
            }

            gl.bind_vertex_array(None);
            gl.use_program(None);
            gl.disable(glow::SCISSOR_TEST);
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

unsafe fn compile_program(
    gl: &glow::Context,
    vs_src: &str,
    fs_src: &str,
) -> Result<glow::Program, String> {
    unsafe {
        let program = gl.create_program()?;
        let vs = compile_shader(gl, glow::VERTEX_SHADER, vs_src)?;
        let fs = compile_shader(gl, glow::FRAGMENT_SHADER, fs_src)?;
        gl.attach_shader(program, vs);
        gl.attach_shader(program, fs);
        gl.link_program(program);
        gl.delete_shader(vs);
        gl.delete_shader(fs);
        if !gl.get_program_link_status(program) {
            let log = gl.get_program_info_log(program);
            gl.delete_program(program);
            return Err(format!("Shader link error: {log}"));
        }
        Ok(program)
    }
}

unsafe fn compile_shader(
    gl: &glow::Context,
    shader_type: u32,
    src: &str,
) -> Result<glow::Shader, String> {
    unsafe {
        let shader = gl.create_shader(shader_type)?;
        gl.shader_source(shader, src);
        gl.compile_shader(shader);
        if !gl.get_shader_compile_status(shader) {
            let log = gl.get_shader_info_log(shader);
            gl.delete_shader(shader);
            return Err(format!("Shader compile error: {log}"));
        }
        Ok(shader)
    }
}

const BG_VERT_BODY: &str = r#"
layout(location = 0) in vec4 i_rect;
layout(location = 1) in vec4 i_color;

uniform vec2 u_viewport;
out vec4 v_color;

void main() {
    vec2 corner = vec2(float(gl_VertexID & 1), float((gl_VertexID >> 1) & 1));
    vec2 px = i_rect.xy + corner * i_rect.zw;
    vec2 ndc = (px / u_viewport) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
    v_color = i_color;
}
"#;

const BG_FRAG_BODY: &str = r#"
in vec4 v_color;
out vec4 o_color;

void main() {
    o_color = v_color;
}
"#;

const GLYPH_VERT_BODY: &str = r#"
layout(location = 0) in vec4 i_rect;
layout(location = 1) in vec4 i_uv;
layout(location = 2) in vec4 i_color;

uniform vec2 u_viewport;
out vec2 v_uv;
out vec4 v_color;

void main() {
    vec2 corner = vec2(float(gl_VertexID & 1), float((gl_VertexID >> 1) & 1));
    vec2 px = i_rect.xy + corner * i_rect.zw;
    vec2 ndc = (px / u_viewport) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
    v_uv = mix(i_uv.xy, i_uv.zw, corner);
    v_color = i_color;
}
"#;

const GLYPH_FRAG_BODY: &str = r#"
uniform sampler2D u_atlas;
in vec2 v_uv;
in vec4 v_color;
out vec4 o_color;

void main() {
    float alpha = texture(u_atlas, v_uv).r;
    o_color = vec4(v_color.rgb, v_color.a * alpha);
}
"#;

const IMG_VERT_BODY: &str = r#"
layout(location = 0) in vec4 i_rect;

uniform vec2 u_viewport;
out vec2 v_uv;

void main() {
    vec2 corner = vec2(float(gl_VertexID & 1), float((gl_VertexID >> 1) & 1));
    vec2 px = i_rect.xy + corner * i_rect.zw;
    vec2 ndc = (px / u_viewport) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
    v_uv = corner;
}
"#;

const IMG_FRAG_BODY: &str = r#"
uniform sampler2D u_tex;
in vec2 v_uv;
out vec4 o_color;

void main() {
    o_color = texture(u_tex, v_uv);
}
"#;
