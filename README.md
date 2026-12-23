# PKG Extractor

App para Mac que abre archivos `.pkg` de PS4, muestra lo que contienen y los extrae.

## Uso

1. Arrastra un `.pkg` a la ventana (o pulsa **Elegir archivo…**).
2. Revisa la carátula, el título, la versión y el árbol de archivos.
3. Pulsa **Extraer**.

Se crea una carpeta nueva con el ID y el título en el mismo lugar donde está el `.pkg`. Al terminar puedes abrirla en [Explorer](https://github.com/SebastianEPH/Explorer-macOS) o, si no lo tienes instalado, en Finder. El `.pkg` original no se modifica, y si cancelas no quedan archivos a medias.

## Instalación

Requiere macOS 13 o superior y un Mac con Apple Silicon.

1. Descarga `PKG-Extractor-macOS-arm64.zip` desde [Releases](https://github.com/SebastianEPH/PKGExtractor/releases/latest) y descomprímelo.
2. Abre `PKG Extractor.app`. Es portable: funciona desde cualquier carpeta o un USB, sin instalar nada más. Si quieres, muévela a Aplicaciones.

La app no está notarizada por Apple, así que macOS la bloquea la primera vez. Para permitirla, ve a **Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente**.

## Limitaciones

- Extrae *fake PKG* (homebrew y copias propias). Los PKG oficiales de PS Store están cifrados: se ven sus datos básicos, pero no se puede extraer el contenido.
- No abre instaladores `.pkg` de macOS ni PKG de PS3, PS Vita o PS5.

## Compilar

Necesitas Xcode y Rust (`brew install rust`).

```bash
./build.sh     # genera la app y el zip en build/
./install.sh   # compila, instala en /Applications y abre la app
```

- `Sources/`: interfaz en SwiftUI.
- `engine/`: motor de lectura y extracción en Rust. Pruebas: `cargo test --manifest-path engine/Cargo.toml`.

## Créditos y licencia

Usa las librerías de [Orbis](https://github.com/videobitva/orbis). Código bajo licencia [MIT](LICENSE).
