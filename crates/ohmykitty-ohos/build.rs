fn main() {
    napi_build_ohos::setup();
    println!("cargo:rustc-link-lib=EGL");
    println!("cargo:rustc-link-lib=GLESv3");
}
