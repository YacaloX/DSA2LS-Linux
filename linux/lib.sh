#!/usr/bin/env bash
# lib.sh — utilidades compartidas por los scripts de linux/.
# Se carga con: . "$HERE/lib.sh"
#
# No ejecutar directamente.

# Devuelve las opciones -O adecuadas para que U-Boot y el kernel 6.x lean la
# imagen sin problemas, adaptándose a la versión de e2fsprogs.
ext4_feature_opts() {
  local opts="^64bit,^metadata_csum"
  local ver
  ver=$(mkfs.ext4 -V 2>&1 | sed -n 's/.*mke2fs[[:space:]]\{1,\}\([0-9][0-9.]*\).*/\1/p' | head -n1)
  if [ -n "$ver" ]; then
    # orphan_file se añadió en e2fsprogs 1.47; solo lo desactivamos si existe.
    if [ "$(printf '%s\n%s\n' "$ver" "1.47" | sort -V | head -n1)" = "1.47" ]; then
      opts="$opts,^orphan_file"
    fi
  fi
  echo "$opts"
}

# mkfs_ext4 <imagen> <etiqueta> <tamaño_MiB> <directorio_origen>
mkfs_ext4() {
  local img="$1" label="$2" size_mb="$3" src="$4"
  local opts
  opts=$(ext4_feature_opts)
  rm -f "$img"
  truncate -s "${size_mb}M" "$img"
  mkfs.ext4 -q -F -L "$label" -b 4096 -m 1 -O "$opts" -d "$src" "$img"
}
