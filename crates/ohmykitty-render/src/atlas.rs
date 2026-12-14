//! Dynamic GPU Glyph Atlas (R8 alpha texture with shelf packing).

use std::collections::HashMap;

use glow::HasContext;

use crate::font::{FontCollection, GlyphKey};

pub const ATLAS_SIZE: i32 = 1024;
const PADDING: i32 = 1;

#[derive(Debug, Clone, Copy)]
pub struct AtlasEntry {
    pub u0: f32,
    pub v0: f32,
    pub u1: f32,
    pub v1: f32,
    pub width: f32,
    pub height: f32,
    pub left: f32,
    pub top: f32,
}

pub struct GlyphAtlas {
    texture: glow::Texture,
    entries: HashMap<GlyphKey, AtlasEntry>,
    cursor_x: i32,
    cursor_y: i32,
    shelf_height: i32,
}

impl GlyphAtlas {
    /// Allocate an empty `ATLAS_SIZE x ATLAS_SIZE` R8 texture on the current GL context.
    ///
    /// # Safety
    /// Requires a current OpenGL ES 3.0 / OpenGL 3.3+ context.
    pub unsafe fn new(gl: &glow::Context) -> Result<Self, String> {
        unsafe {
            let texture = gl.create_texture()?;
            gl.bind_texture(glow::TEXTURE_2D, Some(texture));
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

            let zeros = vec![0u8; (ATLAS_SIZE * ATLAS_SIZE) as usize];
            gl.tex_image_2d(
                glow::TEXTURE_2D,
                0,
                glow::R8 as i32,
                ATLAS_SIZE,
                ATLAS_SIZE,
                0,
                glow::RED,
                glow::UNSIGNED_BYTE,
                glow::PixelUnpackData::Slice(Some(&zeros)),
            );
            gl.bind_texture(glow::TEXTURE_2D, None);

            Ok(Self {
                texture,
                entries: HashMap::with_capacity(512),
                cursor_x: PADDING,
                cursor_y: PADDING,
                shelf_height: 0,
            })
        }
    }

    pub fn texture(&self) -> glow::Texture {
        self.texture
    }

    pub unsafe fn clear(&mut self, gl: &glow::Context) {
        self.entries.clear();
        self.cursor_x = PADDING;
        self.cursor_y = PADDING;
        self.shelf_height = 0;
        unsafe {
            let zeros = vec![0u8; (ATLAS_SIZE * ATLAS_SIZE) as usize];
            gl.bind_texture(glow::TEXTURE_2D, Some(self.texture));
            gl.pixel_store_i32(glow::UNPACK_ALIGNMENT, 1);
            gl.tex_sub_image_2d(
                glow::TEXTURE_2D,
                0,
                0,
                0,
                ATLAS_SIZE,
                ATLAS_SIZE,
                glow::RED,
                glow::UNSIGNED_BYTE,
                glow::PixelUnpackData::Slice(Some(&zeros)),
            );
            gl.bind_texture(glow::TEXTURE_2D, None);
        }
    }

    /// Look up or rasterize + upload a glyph into the GPU atlas.
    ///
    /// # Safety
    /// Requires a current OpenGL ES 3.0 / OpenGL 3.3+ context.
    pub unsafe fn get_or_insert(
        &mut self,
        gl: &glow::Context,
        fonts: &mut FontCollection,
        key: GlyphKey,
    ) -> Option<AtlasEntry> {
        if let Some(&entry) = self.entries.get(&key) {
            return Some(entry);
        }

        let glyph = fonts.rasterize(key)?;
        if glyph.width == 0 || glyph.height == 0 {
            let empty = AtlasEntry {
                u0: 0.0,
                v0: 0.0,
                u1: 0.0,
                v1: 0.0,
                width: 0.0,
                height: 0.0,
                left: 0.0,
                top: 0.0,
            };
            self.entries.insert(key, empty);
            return Some(empty);
        }

        let w = glyph.width as i32;
        let h = glyph.height as i32;

        if self.cursor_x + w + PADDING > ATLAS_SIZE {
            self.cursor_x = PADDING;
            self.cursor_y += self.shelf_height + PADDING;
            self.shelf_height = 0;
        }
        if self.cursor_y + h + PADDING > ATLAS_SIZE {
            unsafe { self.clear(gl) };
        }

        let x = self.cursor_x;
        let y = self.cursor_y;
        self.cursor_x += w + PADDING;
        self.shelf_height = self.shelf_height.max(h);

        unsafe {
            gl.bind_texture(glow::TEXTURE_2D, Some(self.texture));
            gl.pixel_store_i32(glow::UNPACK_ALIGNMENT, 1);
            gl.tex_sub_image_2d(
                glow::TEXTURE_2D,
                0,
                x,
                y,
                w,
                h,
                glow::RED,
                glow::UNSIGNED_BYTE,
                glow::PixelUnpackData::Slice(Some(&glyph.data)),
            );
            gl.bind_texture(glow::TEXTURE_2D, None);
        }

        let inv = 1.0 / ATLAS_SIZE as f32;
        let entry = AtlasEntry {
            u0: x as f32 * inv,
            v0: y as f32 * inv,
            u1: (x + w) as f32 * inv,
            v1: (y + h) as f32 * inv,
            width: w as f32,
            height: h as f32,
            left: glyph.left as f32,
            top: glyph.top as f32,
        };
        self.entries.insert(key, entry);
        Some(entry)
    }

    pub unsafe fn destroy(&self, gl: &glow::Context) {
        unsafe { gl.delete_texture(self.texture) };
    }
}
