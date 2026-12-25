#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build/fixture/{META-INF,OPS/text}
cd build/fixture
printf 'application/epub+zip' > mimetype
echo '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>' > META-INF/container.xml
echo '<package xmlns="http://www.idpf.org/2007/opf"><manifest><item id="a" href="text/a.xhtml"/><item id="b" href="text/b%20page.xhtml"/></manifest><spine><itemref idref="b"/><itemref idref="a"/></spine></package>' > OPS/book.opf
echo '<html><body><p>Second.</p></body></html>' > OPS/text/a.xhtml
echo '<html><body><p>First &amp; <em>best.</em></p></body></html>' > 'OPS/text/b page.xhtml'
zip -q0 ../test.epub mimetype
zip -qr ../test.epub META-INF OPS
cd ../..
build/Tests/Passage.app/Contents/MacOS/Passage --test "$@"
