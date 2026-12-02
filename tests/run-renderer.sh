#!/bin/sh
set -eu

if [ "$#" -lt 1 ]; then
    echo "Usage: $0 /absolute/path/to/gs [--icc /path/to/cmyk.icc] [--large]" >&2
    exit 2
fi
gs=$1
shift
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
fixtures=$(mktemp -d)
trap 'rm -rf "$fixtures"' EXIT HUP INT TERM
mkdir "$fixtures/cache"
export XDG_CACHE_HOME="$fixtures/cache"

python3 "$here/make-fixtures.py" "$fixtures"
"$gs" -q -dBATCH -dNOPAUSE -sDEVICE=pdfwrite "-sOutputFile=$fixtures/embedded-font.pdf" \
    -c '<</NeverEmbed []>> setdistillerparams' -f "$fixtures/embedded-font.ps"
"$gs" -q -dBATCH -dNOPAUSE -sDEVICE=pdfwrite "-sOutputFile=$fixtures/protected.pdf" \
    -sUserPassword=fixture -sOwnerPassword=fixture-owner -dEncryptionR=3 -dKeyLength=128 -f "$fixtures/small.pdf"
"$gs" --version
dotnet run --project "$here/RendererTests.csproj" -c Release -- "$gs" "$fixtures" "$@"
