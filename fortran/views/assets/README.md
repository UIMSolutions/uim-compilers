# Vendored front-end libraries

These files are compiled into the server and served under `/assets/`, so the
service works without internet access and its Content-Security-Policy only has
to allow its own origin.

| File | Package | License |
|---|---|---|
| `tabler.min.css` | [@tabler/core](https://www.npmjs.com/package/@tabler/core) 1.7.3, `dist/css/tabler.min.css` without its source map comment | MIT (`LICENSE.tabler`) |
| `htmx.min.js` | [htmx.org](https://www.npmjs.com/package/htmx.org) 2.0.11, `dist/htmx.min.js` | 0BSD (`LICENSE.htmx`) |

Browsers cache these files for a year. After an update, also change the version
in the paths in `source/uim/compilers/fortran/presentation/http/assets.d`.
