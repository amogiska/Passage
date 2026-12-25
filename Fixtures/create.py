"""Optional regeneration only. The app and tests use the saved fixtures."""
from reportlab.pdfgen.canvas import Canvas
from reportlab.lib.utils import ImageReader
from PIL import Image, ImageDraw, ImageFont
from pathlib import Path
import plistlib
root = Path(__file__).parent
lines = ['The harbor fell silent.', 'Who is there?', 'Run for the hills!', 'She whispered softly.', 'The moon rose again.']
pdf = Canvas(str(root/'story.pdf'),pagesize=(400,240))
for page in (lines[:3], lines[3:]):
    pdf.setFont('Times-Roman',20)
    for i,text in enumerate(page):
        pdf.drawString(32,180-42*i,text)
    pdf.showPage()
pdf.save()
scan = Canvas(str(root/'scan.pdf'), pagesize=(400,240))
im=Image.new('RGB',(1200,720),'white')
ImageDraw.Draw(im).text((90,120),'A bright star above the harbor.',fill='black',font=ImageFont.truetype('/System/Library/Fonts/Supplemental/Georgia.ttf',56))
scan.drawImage(ImageReader(im),0,0,400,240)
scan.save()
page = '<html><head><title>Skip this</title></head><body><main><aside>Ads</aside><article><nav>Index</nav><div hidden>Hidden</div>' + ''.join('<p>'+t+'</p>' for t in lines) + '<form>Subscribe</form><div aria-hidden="true">Icon</div><script>bad()</script></article><footer>Links</footer></main></body></html>'
(root/'blog.html').write_text(page)
(root/'blog.webarchive').write_bytes(plistlib.dumps({'WebMainResource':{'WebResourceData':page.encode(),'WebResourceMIMEType':'text/html'}},fmt=plistlib.FMT_BINARY))
