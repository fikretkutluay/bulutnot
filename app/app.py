"""BulutNot - ders notu paylaşım uygulaması.

Aynı kod hem IaaS (Azure sanal sunucu) hem PaaS (Render) üzerinde çalışır.
Ortama özgü her şey ortam değişkenlerinden okunur:
  DATA_DIR       SQLite veri tabanının durduğu klasör (IaaS'ta ayrı veri diski: /data)
  PLATFORM_ADI   /api/saglik yanıtında görünen ortam adı ("IaaS - Azure VM" gibi)
"""
import os
import platform
import socket
import sqlite3
from datetime import datetime, timezone

from flask import Flask, abort, g, jsonify, redirect, render_template, request, url_for

DATA_DIR = os.environ.get("DATA_DIR", os.path.join(os.path.dirname(__file__), "data"))
DB_PATH = os.path.join(DATA_DIR, "bulutnot.db")
PLATFORM_ADI = os.environ.get("PLATFORM_ADI", "Yerel geliştirme")
BASLANGIC = datetime.now(timezone.utc)

app = Flask(__name__)
app.json.ensure_ascii = False  # Türkçe karakterler JSON'da okunur kalsın


def db():
    if "db" not in g:
        os.makedirs(DATA_DIR, exist_ok=True)
        g.db = sqlite3.connect(DB_PATH)
        g.db.row_factory = sqlite3.Row
        g.db.execute(
            """CREATE TABLE IF NOT EXISTS notlar (
                   id INTEGER PRIMARY KEY AUTOINCREMENT,
                   ders TEXT NOT NULL,
                   baslik TEXT NOT NULL,
                   icerik TEXT NOT NULL,
                   olusturma TEXT NOT NULL
               )"""
        )
    return g.db


@app.teardown_appcontext
def kapat(_exc):
    conn = g.pop("db", None)
    if conn is not None:
        conn.close()


def satir_to_dict(r):
    return {k: r[k] for k in r.keys()}


def not_ekle(ders, baslik, icerik):
    ders, baslik, icerik = (s.strip() for s in (ders, baslik, icerik))
    if not (ders and baslik and icerik):
        return None
    zaman = datetime.now(timezone.utc).isoformat(timespec="seconds")
    cur = db().execute(
        "INSERT INTO notlar (ders, baslik, icerik, olusturma) VALUES (?, ?, ?, ?)",
        (ders[:60], baslik[:120], icerik[:5000], zaman),
    )
    db().commit()
    return cur.lastrowid


# ---------- Web arayüzü ----------
@app.get("/")
def anasayfa():
    ders = request.args.get("ders", "").strip()
    if ders:
        notlar = db().execute(
            "SELECT * FROM notlar WHERE ders = ? ORDER BY id DESC", (ders,)
        ).fetchall()
    else:
        notlar = db().execute("SELECT * FROM notlar ORDER BY id DESC").fetchall()
    dersler = [r["ders"] for r in db().execute("SELECT DISTINCT ders FROM notlar ORDER BY ders")]
    return render_template(
        "index.html", notlar=notlar, dersler=dersler, secili=ders, platform_adi=PLATFORM_ADI
    )


@app.post("/notlar")
def form_ekle():
    f = request.form
    not_ekle(f.get("ders", ""), f.get("baslik", ""), f.get("icerik", ""))
    return redirect(url_for("anasayfa"))


@app.post("/notlar/<int:not_id>/sil")
def form_sil(not_id):
    db().execute("DELETE FROM notlar WHERE id = ?", (not_id,))
    db().commit()
    return redirect(url_for("anasayfa"))


# ---------- REST API ----------
@app.get("/api/saglik")
def saglik():
    adet = db().execute("SELECT COUNT(*) FROM notlar").fetchone()[0]
    return jsonify(
        durum="calisiyor",
        platform=PLATFORM_ADI,
        sunucu=socket.gethostname(),
        python=platform.python_version(),
        isletim_sistemi=platform.platform(),
        veri_tabani=DB_PATH,
        not_sayisi=adet,
        calisma_suresi_sn=int((datetime.now(timezone.utc) - BASLANGIC).total_seconds()),
        zaman=datetime.now(timezone.utc).isoformat(timespec="seconds"),
    )


@app.get("/api/notlar")
def api_liste():
    ders = request.args.get("ders")
    if ders:
        rows = db().execute("SELECT * FROM notlar WHERE ders = ? ORDER BY id DESC", (ders,))
    else:
        rows = db().execute("SELECT * FROM notlar ORDER BY id DESC")
    return jsonify([satir_to_dict(r) for r in rows])


@app.get("/api/notlar/<int:not_id>")
def api_tek(not_id):
    r = db().execute("SELECT * FROM notlar WHERE id = ?", (not_id,)).fetchone()
    if r is None:
        abort(404)
    return jsonify(satir_to_dict(r))


@app.post("/api/notlar")
def api_ekle():
    veri = request.get_json(silent=True) or {}
    yeni_id = not_ekle(veri.get("ders", ""), veri.get("baslik", ""), veri.get("icerik", ""))
    if yeni_id is None:
        return jsonify(hata="ders, baslik ve icerik alanları zorunludur"), 400
    r = db().execute("SELECT * FROM notlar WHERE id = ?", (yeni_id,)).fetchone()
    return jsonify(satir_to_dict(r)), 201


@app.delete("/api/notlar/<int:not_id>")
def api_sil(not_id):
    cur = db().execute("DELETE FROM notlar WHERE id = ?", (not_id,))
    db().commit()
    if cur.rowcount == 0:
        abort(404)
    return "", 204


@app.errorhandler(404)
def bulunamadi(_e):
    if request.path.startswith("/api/"):
        return jsonify(hata="bulunamadi"), 404
    return "Sayfa bulunamadı", 404


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", 5000)), debug=True)
