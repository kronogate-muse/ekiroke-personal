#!/usr/bin/env python3
"""
stations.json 生成スクリプト

TERAREN Station & Railway API (https://train.teraren.com/) から
全国の路線・駅データを取得し、アプリ同梱用の stations.json を作る。

このAPIのデータは国土交通省「国土数値情報」等を基にした公開データで、
駅データ.jp と同じ系統（station_cd / station_g_cd のコード体系）のデータ。

処理内容:
  1. /companies.json を全ページ取得して事業者名マップを作る
  2. /lines.json を全ページ取得（624路線前後）
  3. 各路線の /lines/{line_cd}/stations.json を全ページ取得
  4. e_status == 1（未開業・計画中）の駅は除外。営業中(0)と廃止(2)は残す
     （駅メモは廃駅も対象のため）
  5. 乗り換え駅の集約（駅メモ式グループ化）:
     - station_g_cd が同じ駅は1点にまとめる
     - さらに「同名かつ500m以内」の駅も1点にまとめる（事業者をまたぐ乗換駅対策）
  6. name / line（代表路線）/ company（代表事業者）/ lat / lon を出力

使い方:
  python3 tools/build_stations.py [--out EkirokePersonal/stations.json]

APIへの負荷を抑えるため、リクエスト間に小さなスリープを入れている。
全件取得には数分かかる。
"""

import argparse
import json
import math
import sys
import time
import urllib.request

BASE = "https://train.teraren.com"
USER_AGENT = "ekiroke-personal-builder/0.1 (personal project; station data build)"
SLEEP_SEC = 0.15


def fetch_json(path: str, retries: int = 3):
    url = f"{BASE}{path}"
    last_err = None
    for attempt in range(retries):
        req = urllib.request.Request(
            url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"}
        )
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                return json.load(resp)
        except Exception as e:  # noqa: BLE001
            last_err = e
            time.sleep(1.0 * (attempt + 1))
    raise RuntimeError(f"取得に失敗しました: {url} ({last_err})")


def fetch_all_pages(path_template: str, key: str):
    """page=1,2,... と辿り、新規キーが無くなったページで止める。
    このAPIは最終ページを超えると最終ページの内容を繰り返すため、
    『新規ゼロ』を終了条件にする。"""
    seen = {}
    page = 1
    while True:
        items = fetch_json(f"{path_template}?page={page}")
        new_items = [it for it in items if it[key] not in seen]
        for it in new_items:
            seen[it[key]] = it
        if not new_items:
            break
        page += 1
        time.sleep(SLEEP_SEC)
        if page > 200:
            raise RuntimeError(f"ページ数が異常です: {path_template}")
    return list(seen.values())


def planar_meters(lat1, lon1, lat2, lon2):
    """簡易（2次元平面）距離。アプリ側の計算と揃えている。"""
    d_lat = math.radians(lat2 - lat1)
    d_lon = math.radians(lon2 - lon1)
    mean_lat = math.radians((lat1 + lat2) / 2.0)
    x = d_lon * math.cos(mean_lat)
    return math.hypot(x, d_lat) * 6_371_000


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="EkirokePersonal/stations.json")
    args = parser.parse_args()

    print("事業者を取得中...", file=sys.stderr)
    companies = fetch_all_pages("/companies.json", "company_cd")
    company_name = {c["company_cd"]: c["company_name"] for c in companies}
    print(f"  事業者: {len(companies)} 件", file=sys.stderr)

    print("路線を取得中...", file=sys.stderr)
    lines = fetch_all_pages("/lines.json", "line_cd")
    line_info = {
        l["line_cd"]: {
            "line_name": l["line_name_h"] or l["line_name"],
            "company": company_name.get(l["company_cd"]),
        }
        for l in lines
    }
    print(f"  路線: {len(lines)} 件", file=sys.stderr)

    print("駅を取得中（路線ごと・並列）...", file=sys.stderr)
    raw_stations = {}  # station_cd -> record

    def fetch_line_stations(line):
        return fetch_all_pages(
            f"/lines/{line['line_cd']}/stations.json", "station_cd"
        )

    from concurrent.futures import ThreadPoolExecutor, as_completed

    done = 0
    with ThreadPoolExecutor(max_workers=6) as pool:
        futures = {pool.submit(fetch_line_stations, line): line for line in lines}
        for fut in as_completed(futures):
            for st in fut.result():
                raw_stations.setdefault(st["station_cd"], st)
            done += 1
            if done % 100 == 0:
                print(f"  {done}/{len(lines)} 路線完了, 駅 {len(raw_stations)} 件", file=sys.stderr)
    print(f"  駅（集約前）: {len(raw_stations)} 件", file=sys.stderr)

    # --- 集約フェーズ1: station_g_cd でまとめる ---
    groups = {}  # g_cd -> {name, lat, lon, line_cd, count}
    for st in raw_stations.values():
        if st.get("e_status") == 1:
            continue  # 未開業・計画中は除外
        try:
            lat = float(st["lat"])
            lon = float(st["lon"])
        except (TypeError, ValueError):
            continue
        g = st["station_g_cd"]
        if g not in groups:
            groups[g] = {
                "name": st["station_name"],
                "lat": lat,
                "lon": lon,
                "line_cd": st["line_cd"],
            }
    merged = list(groups.values())
    print(f"  駅（g_cd集約後）: {len(merged)} 件", file=sys.stderr)

    # --- 集約フェーズ2: 同名かつ500m以内をまとめる ---
    merged.sort(key=lambda s: s["name"])
    final = []
    by_name = {}
    for st in merged:
        placed = False
        for rep in by_name.get(st["name"], []):
            if planar_meters(st["lat"], st["lon"], rep["lat"], rep["lon"]) < 500:
                placed = True
                break
        if not placed:
            by_name.setdefault(st["name"], []).append(st)
            final.append(st)
    print(f"  駅（同名近接集約後）: {len(final)} 件", file=sys.stderr)

    out = []
    for st in final:
        info = line_info.get(st["line_cd"], {})
        out.append(
            {
                "name": st["name"],
                "line": info.get("line_name"),
                "company": info.get("company"),
                "lat": round(st["lat"], 6),
                "lon": round(st["lon"], 6),
            }
        )
    out.sort(key=lambda s: s["name"])

    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print(f"書き出しました: {args.out} ({len(out)} 駅)", file=sys.stderr)


if __name__ == "__main__":
    main()
