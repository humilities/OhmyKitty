//! Minimal EGL 1.4 / OpenGL ES 3.0 surface & context wrapper for HarmonyOS `OH_NativeWindow`.

use std::ffi::c_void;
use std::sync::Arc;

use khronos_egl as egl;

pub struct OhosEglContext {
    egl: egl::Instance<egl::Static>,
    display: egl::Display,
    surface: egl::Surface,
    context: egl::Context,
    gl: Arc<glow::Context>,
}

impl OhosEglContext {
    /// Create an EGL window surface & OpenGL ES 3.0 context bound to `OH_NativeWindow`.
    ///
    /// # Safety
    /// `native_window` must be a valid `OHNativeWindow*` owned by the active `XComponent`.
    pub unsafe fn new(native_window: *mut c_void) -> Result<Self, String> {
        let egl_inst = egl::Instance::new(egl::Static);
        let display = unsafe { egl_inst.get_display(egl::DEFAULT_DISPLAY) }
            .ok_or_else(|| "eglGetDisplay failed".to_string())?;

        egl_inst
            .initialize(display)
            .map_err(|e| format!("eglInitialize failed: {e}"))?;

        let attribs = [
            egl::RENDERABLE_TYPE,
            egl::OPENGL_ES3_BIT,
            egl::SURFACE_TYPE,
            egl::WINDOW_BIT,
            egl::RED_SIZE,
            8,
            egl::GREEN_SIZE,
            8,
            egl::BLUE_SIZE,
            8,
            egl::ALPHA_SIZE,
            8,
            egl::NONE,
        ];

        let config = egl_inst
            .choose_first_config(display, &attribs)
            .map_err(|e| format!("eglChooseConfig failed: {e}"))?
            .ok_or_else(|| "No matching EGL ES3 config found".to_string())?;

        let surface = unsafe {
            egl_inst.create_window_surface(display, config, native_window as egl::NativeWindowType, None)
        }
        .map_err(|e| format!("eglCreateWindowSurface failed: {e}"))?;

        let ctx_attribs = [egl::CONTEXT_CLIENT_VERSION, 3, egl::NONE];
        let context = egl_inst
            .create_context(display, config, None, &ctx_attribs)
            .map_err(|e| format!("eglCreateContext (ES3) failed: {e}"))?;

        egl_inst
            .make_current(display, Some(surface), Some(surface), Some(context))
            .map_err(|e| format!("eglMakeCurrent failed: {e}"))?;

        let _ = egl_inst.swap_interval(display, 1);

        let gl = Arc::new(unsafe {
            glow::Context::from_loader_function(|name| {
                egl_inst
                    .get_proc_address(name)
                    .map(|f| f as *const c_void)
                    .unwrap_or(std::ptr::null())
            })
        });

        Ok(Self {
            egl: egl_inst,
            display,
            surface,
            context,
            gl,
        })
    }

    pub fn gl(&self) -> &glow::Context {
        &self.gl
    }

    pub fn swap_buffers(&self) {
        let _ = self.egl.swap_buffers(self.display, self.surface);
    }

    pub fn destroy(self) {
        let _ = self.egl.make_current(self.display, None, None, None);
        let _ = self.egl.destroy_surface(self.display, self.surface);
        let _ = self.egl.destroy_context(self.display, self.context);
    }
}
