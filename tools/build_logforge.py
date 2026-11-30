"""Builds LogForge/LogForge.html: the page template with logforge.js inlined (one offline file)."""
import pathlib

here = pathlib.Path(__file__).resolve().parent.parent / "LogForge"
page = (here / "LogForge.src.html").read_text()
core = (here / "logforge.js").read_text()
assert page.count("/*__LOGFORGE__*/") == 1
(here / "LogForge.html").write_text(page.replace("/*__LOGFORGE__*/", core))
print("wrote", here / "LogForge.html")
