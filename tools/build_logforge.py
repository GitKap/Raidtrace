"""Builds LogForge/LogForge.html: the page template with tables112.js, convert112.js and logforge.js inlined
(one offline file)."""
import pathlib

here = pathlib.Path(__file__).resolve().parent.parent / "LogForge"
page = (here / "LogForge.src.html").read_text()
# order matters: the 1.12 tables and converter define globals that logforge.js picks up
core = "\n".join((here / f).read_text() for f in ("tables112.js", "convert112.js", "logforge.js"))
assert page.count("/*__LOGFORGE__*/") == 1
(here / "LogForge.html").write_text(page.replace("/*__LOGFORGE__*/", core))
print("wrote", here / "LogForge.html")
