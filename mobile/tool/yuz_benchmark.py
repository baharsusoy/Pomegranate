#!/usr/bin/env python3
"""Gerçek mobilefacenet.tflite ve canlı veritabanı (192.168.1.2:8080) doğrulama/benchmark aracı.

Kullanım:
    python3 mobile/tool/yuz_benchmark.py --api-url http://192.168.1.2:8080
    python3 mobile/tool/yuz_benchmark.py --students-json /yol/students.json
"""

from __future__ import annotations

import argparse
import json
import math
import pathlib
import sys
import time
import urllib.request

import numpy as np
from PIL import Image, ImageDraw, ImageFilter


def load_interpreter(model_path: pathlib.Path, num_threads: int):
    try:
        from ai_edge_litert.interpreter import Interpreter
    except ImportError:
        from tflite_runtime.interpreter import Interpreter  # type: ignore
    it = Interpreter(model_path=str(model_path), num_threads=num_threads)
    it.allocate_tensors()
    return it


def keskinlik_dart(rgb_u8: np.ndarray) -> float:
    """Dart tarafındaki yuz_girdisi.dart -> keskinlik() fonksiyonunun birebir karşılığı."""
    g = (rgb_u8.astype(np.float32) - 127.5) / 128.0
    h, w, _ = g.shape

    def lap_var(kutu: int) -> float:
        gw, gh = w // kutu, h // kutu
        if gw < 3 or gh < 3:
            return 0.0
        lum = g[: gh * kutu, : gw * kutu].sum(axis=2, dtype=np.float64)
        s = lum.reshape(gh, kutu, gw, kutu).sum(axis=(1, 3))
        lap = s[1:-1, :-2] + s[1:-1, 2:] + s[:-2, 1:-1] + s[2:, 1:-1] - 4.0 * s[1:-1, 1:-1]
        olcek = float((kutu * kutu * 3) ** 2)
        return float(np.var(lap)) / olcek

    kaba, ince = lap_var(8), lap_var(4)
    if kaba <= 1e-12:
        return 0.0 if ince <= 1e-12 else 10.0
    return ince / kaba


def crop_aligned(pil_img: Image.Image, cx: float, cy: float, kenar: float, roll_deg: float = 0.0) -> np.ndarray:
    w = h = 112
    im = np.array(pil_img, dtype=np.float32)
    ih, iw, _ = im.shape
    rad = math.radians(roll_deg)
    ca, sa = math.cos(rad), math.sin(rad)
    step = kenar / w
    ys = ((np.arange(h) + 0.5) * step - kenar * 0.5)[:, None]
    xs = ((np.arange(w) + 0.5) * step - kenar * 0.5)[None, :]
    # ML Kit headEulerAngleZ (CCW pozitif) -> dik görüntüye hizalama.
    u = np.clip(cx + xs * ca + ys * sa, 0, iw - 1)
    v = np.clip(cy - xs * sa + ys * ca, 0, ih - 1)
    x0 = np.floor(u).astype(int)
    y0 = np.floor(v).astype(int)
    x1 = np.minimum(x0 + 1, iw - 1)
    y1 = np.minimum(y0 + 1, ih - 1)
    fx = (u - x0)[..., None]
    fy = (v - y0)[..., None]
    out = (im[y0, x0] * (1 - fx) + im[y0, x1] * fx) * (1 - fy) + (im[y1, x0] * (1 - fx) + im[y1, x1] * fx) * fy
    return np.clip(out, 0, 255).astype(np.uint8)


def make_synthetic_face(size: int = 256) -> Image.Image:
    rng = np.random.default_rng(7)
    base = Image.new("RGB", (size, size), (60, 55, 50))
    dr = ImageDraw.Draw(base)
    dr.ellipse([54, 34, 202, 222], fill=(195, 160, 140))
    dr.chord([52, 24, 204, 130], 180, 360, fill=(38, 30, 26))
    dr.rectangle([82, 92, 114, 99], fill=(45, 35, 30))
    dr.rectangle([142, 92, 174, 99], fill=(45, 35, 30))
    dr.ellipse([86, 104, 112, 118], fill=(235, 232, 228))
    dr.ellipse([144, 104, 170, 118], fill=(235, 232, 228))
    dr.ellipse([94, 106, 104, 116], fill=(55, 42, 32))
    dr.ellipse([152, 106, 162, 116], fill=(55, 42, 32))
    dr.polygon([(128, 108), (118, 148), (138, 148)], fill=(172, 136, 118))
    dr.ellipse([104, 168, 152, 182], fill=(155, 88, 86))
    arr = np.array(base, dtype=np.float32) + rng.normal(0, 4.0, (size, size, 3))
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))


def benchmark_model(model_path: pathlib.Path) -> bool:
    print(f"=== 1. TFLite Model Benchmark ({model_path.name}) ===")
    latencies = {}
    for th in (1, 2, 4):
        it = load_interpreter(model_path, th)
        in_idx = it.get_input_details()[0]["index"]
        out_idx = it.get_output_details()[0]["index"]
        x = np.random.default_rng(1).uniform(-1, 1, size=(1, 112, 112, 3)).astype(np.float32)
        for _ in range(5):
            it.set_tensor(in_idx, x)
            it.invoke()
        t0 = time.perf_counter()
        n = 40
        for _ in range(n):
            it.set_tensor(in_idx, x)
            it.invoke()
            _ = it.get_tensor(out_idx)
        ms = (time.perf_counter() - t0) * 1000.0 / n
        latencies[th] = ms
        print(f"  threads={th}: {ms:.2f} ms/yüz")
    print(f"  1 -> 4 thread hızlanma: {latencies[1] / latencies[4]:.2f}x")

    print("\n=== 2. Kafa Eğimi Hizalama (Gerçek MobileFaceNet) ===")
    it = load_interpreter(model_path, 4)
    in_idx = it.get_input_details()[0]["index"]
    out_idx = it.get_output_details()[0]["index"]

    def embed(rgb_u8: np.ndarray) -> np.ndarray:
        inp = ((rgb_u8.astype(np.float32) - 127.5) / 128.0)[None, ...]
        it.set_tensor(in_idx, inp)
        it.invoke()
        v = it.get_tensor(out_idx)[0].astype(np.float64)
        return v / np.linalg.norm(v)

    face = make_synthetic_face(256)
    ref_emb = embed(crop_aligned(face, 128, 128, 220, 0.0))
    ok = True
    for deg in (10, 20, 30):
        # PIL rotate(+deg) CCW döndürür (ML Kit headEulerAngleZ > 0 ile aynı yön).
        tilted = face.rotate(deg, resample=Image.BILINEAR, fillcolor=(60, 55, 50))
        no_align = float(np.dot(ref_emb, embed(crop_aligned(tilted, 128, 128, 220, 0.0))))
        aligned = float(np.dot(ref_emb, embed(crop_aligned(tilted, 128, 128, 220, deg))))
        print(f"  roll=+{deg:2d}°: hizalamasız={no_align:.4f} | hizalamalı={aligned:.4f} | fark={aligned - no_align:+.4f}")
        if aligned < 0.98 or aligned <= no_align:
            ok = False

    print("\n=== 3. Netlik Eşiği (minKeskinlik=0.14) vs Model Benzerliği ===")
    for sig in (0.0, 1.0, 2.0, 3.0):
        im = face if sig == 0.0 else face.filter(ImageFilter.GaussianBlur(sig))
        crop = crop_aligned(im, 128, 128, 220, 0.0)
        net = keskinlik_dart(crop)
        sim = float(np.dot(ref_emb, embed(crop)))
        durum = "GEÇER" if net >= 0.14 else "ELENİR"
        print(f"  blur sigma={sig:.1f}: keskinlik={net:.4f} ({durum}) | cos={sim:.4f}")
    return ok


def clean_embs(embs: list[np.ndarray], min_own: float = 0.55) -> list[np.ndarray]:
    if len(embs) < 3:
        return embs
    kept = [
        e for i, e in enumerate(embs) if max(float(np.dot(e, embs[j])) for j in range(len(embs)) if j != i) >= min_own
    ]
    return kept if kept else embs


def center_norm(v: np.ndarray, mean: np.ndarray | None, alpha: float) -> np.ndarray:
    if mean is None or alpha <= 0:
        return v
    c = v - alpha * mean
    n = np.linalg.norm(c)
    return c / n if n > 1e-12 else v


def benchmark_database(students_raw: list[dict]) -> bool:
    students = []
    for s in students_raw:
        yv = s.get("ogrenciYuzVeri")
        if not yv:
            continue
        obj = json.loads(yv)
        embs = [np.array(e, dtype=np.float64) for e in obj.get("embeddings", [])]
        if embs:
            students.append((s["ogrenciNo"], s["ogrenciAdSoyad"], embs))

    print(f"\n=== 4. Gerçek Veritabanı Analizi ({len(students_raw)} toplam, {len(students)} yüz kayıtlı) ===")
    cleaned = [(no, name, clean_embs(embs)) for no, name, embs in students]
    dropped = sum(len(a[2]) - len(b[2]) for a, b in zip(students, cleaned))
    all_vecs = np.array([e for _, _, embs in students for e in embs])
    print(f"  Aykırı vektör filtresi: {dropped}/{len(all_vecs)} bozuk kayıt elendi")
    print(f"  Anizotropi ||galeri ortalaması||: {np.linalg.norm(np.mean(all_vecs, axis=0)):.4f}")

    def loo_eval(use_opt: bool):
        s_self, s_other = [], []
        top1 = 0
        for i, (no, _, embs) in enumerate(cleaned):
            if len(embs) < 2:
                continue
            for p_idx, probe in enumerate(embs):
                gal = [
                    (ono, [oembs[k] for k in range(len(oembs)) if not (j == i and k == p_idx)])
                    for j, (ono, _, oembs) in enumerate(cleaned)
                ]
                if use_opt and len(gal) >= 12:
                    m = np.mean([np.mean(v, axis=0) / np.linalg.norm(np.mean(v, axis=0)) for _, v in gal], axis=0)
                    alpha = len(gal) / (len(gal) + 15.0)
                else:
                    m, alpha = None, 0.0
                q = center_norm(probe, m, alpha)
                scs = sorted(
                    [(max(float(np.dot(q, center_norm(v, m, alpha))) for v in vecs), ono) for ono, vecs in gal],
                    reverse=True,
                )
                if scs[0][1] == no:
                    top1 += 1
                s_self.append([sc for sc, o in scs if o == no][0])
                s_other.append([sc for sc, o in scs if o != no][0])
        a, b = np.array(s_self), np.array(s_other)
        d_prime = (a.mean() - b.mean()) / math.sqrt(0.5 * (a.var() + b.var()))
        return top1, len(a), d_prime, float(np.median(a)), float(np.percentile(b, 95)), float(np.percentile(b, 99))

    b_top1, n_p, b_d, b_smed, b_p95, b_p99 = loo_eval(False)
    o_top1, _, o_d, o_smed, o_p95, o_p99 = loo_eval(True)
    print(f"  Ham (eski)   : top1={b_top1}/{n_p} ({100*b_top1/n_p:.1f}%) | d'={b_d:.2f} | self_med={b_smed:.3f} | imp_p95={b_p95:.3f} imp_p99={b_p99:.3f}")
    print(f"  Optimize     : top1={o_top1}/{n_p} ({100*o_top1/n_p:.1f}%) | d'={o_d:.2f} | self_med={o_smed:.3f} | imp_p95={o_p95:.3f} imp_p99={o_p99:.3f}")
    return o_d > b_d and o_p99 < b_p99


def main() -> int:
    ap = argparse.ArgumentParser(description="Pomegranate yüz tanıma gerçek model ve DB benchmark aracı")
    ap.add_argument("--api-url", default="http://192.168.1.2:8080", help="Backend kök adresi")
    ap.add_argument("--students-json", type=pathlib.Path, help="Çevrimdışı /api/students JSON dosyası")
    ap.add_argument(
        "--model",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parents[1] / "assets/models/mobilefacenet.tflite",
    )
    args = ap.parse_args()

    model_ok = benchmark_model(args.model)

    students_raw = None
    if args.students_json and args.students_json.exists():
        students_raw = json.loads(args.students_json.read_text(encoding="utf-8"))
    else:
        try:
            with urllib.request.urlopen(f"{args.api_url.rstrip('/')}/api/students", timeout=8) as r:
                students_raw = json.loads(r.read().decode("utf-8"))
        except Exception as exc:
            print(f"\n[Bilgi] Veritabanı sunucusuna ulaşılamadı ({args.api_url}): {exc}")

    db_ok = benchmark_database(students_raw) if students_raw else True
    return 0 if (model_ok and db_ok) else 1


if __name__ == "__main__":
    sys.exit(main())
