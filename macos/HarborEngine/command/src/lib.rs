use proc_macro::TokenStream;

/// The shared helpers mark what the app may call with `#[crate::host::command]`. In the Tauri app
/// that is `tauri::command`; here the function is left as it is, and `commands.rs` calls it.
#[proc_macro_attribute]
pub fn command(_options: TokenStream, function: TokenStream) -> TokenStream {
    function
}
