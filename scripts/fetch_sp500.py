import json
import math
import time
from datetime import datetime, timezone
from io import StringIO
from pathlib import Path

import pandas as pd
import requests
import yfinance as yf

OUTPUT_PATH = Path(__file__).resolve().parent.parent / "data" / "sp500.json"

WIKIPEDIA_URL = "https://en.wikipedia.org/wiki/List_of_S%26P_500_companies"
GITHUB_FALLBACK_CSV = (
    "https://raw.githubusercontent.com/datasets/s-and-p-500-companies/main/data/constituents.csv"
)
MIN_VALID_CONSTITUENTS = 450

HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
        "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
    )
}


def fetch_constituents() -> list[dict]:
    """Fetch S&P 500 symbols, names, and sectors from Wikipedia with GitHub CSV fallback."""
    try:
        resp = requests.get(WIKIPEDIA_URL, headers=HEADERS, timeout=20)
        resp.raise_for_status()
        tables = pd.read_html(StringIO(resp.text))
        df = tables[0]
        records = []
        for _, row in df.iterrows():
            sym = str(row["Symbol"]).strip()
            name = str(row["Security"]).strip()
            sector = str(row.get("GICS Sector", "")).strip()
            if sym:
                records.append({"symbol": sym, "name": name, "sector": sector})
        if len(records) >= MIN_VALID_CONSTITUENTS:
            print(f"Loaded {len(records)} constituents from Wikipedia.")
            return records
    except Exception as exc:
        print(f"Wikipedia fetch failed ({exc}), trying GitHub CSV fallback...")

    resp = requests.get(GITHUB_FALLBACK_CSV, headers=HEADERS, timeout=20)
    resp.raise_for_status()
    df = pd.read_csv(StringIO(resp.text))
    records = []
    for _, row in df.iterrows():
        sym = str(row["Symbol"]).strip()
        name = str(row.get("Security") or row.get("Name") or sym).strip()
        sector = str(row.get("GICS Sector") or row.get("Sector") or "").strip()
        if sym:
            records.append({"symbol": sym, "name": name, "sector": sector})
    print(f"Loaded {len(records)} constituents from fallback CSV.")
    return records


def load_previous_snapshot() -> tuple[set[str], dict[str, dict], dict | None]:
    """Read previous sp500.json active symbols, stock map, and constituent_changes."""
    if not OUTPUT_PATH.exists():
        return set(), {}, None
    try:
        with OUTPUT_PATH.open("r", encoding="utf-8") as f:
            data = json.load(f)
        stocks = data.get("stocks", [])
        prev_active = {
            s["symbol"]
            for s in stocks
            if isinstance(s, dict) and s.get("symbol") and s.get("status") != "removed"
        }
        prev_map = {
            s["symbol"]: s
            for s in stocks
            if isinstance(s, dict) and s.get("symbol")
        }
        return prev_active, prev_map, data.get("constituent_changes")
    except Exception as exc:
        print(f"Warning: could not read previous snapshot ({exc})")
        return set(), {}, None


def pct_change_from_date(series: pd.Series, target_date: pd.Timestamp) -> float | None:
    """Compute percentage change from the closest trading day on or before target_date."""
    subset = series[series.index <= target_date]
    if subset.empty:
        return None
    base_val = float(subset.iloc[-1])
    latest_val = float(series.iloc[-1])
    if base_val <= 0 or math.isnan(base_val) or math.isnan(latest_val):
        return None
    return round(((latest_val / base_val) - 1.0) * 100.0, 2)


def download_history_batched(yf_symbols: list[str], batch_size: int = 80) -> dict[str, pd.Series]:
    """Download 3 years of daily adjusted closes in batches to avoid Yahoo Finance limits."""
    price_map: dict[str, pd.Series] = {}
    for idx in range(0, len(yf_symbols), batch_size):
        batch = yf_symbols[idx : idx + batch_size]
        print(f"Downloading batch {idx // batch_size + 1} ({len(batch)} tickers)...")
        data = yf.download(
            tickers=batch,
            period="3y",
            interval="1d",
            group_by="ticker",
            auto_adjust=True,
            threads=True,
            progress=False,
        )
        if data is None or data.empty:
            continue

        if len(batch) == 1:
            sym = batch[0]
            if "Close" in data.columns:
                s = data["Close"].dropna()
                if not s.empty:
                    price_map[sym] = s
        else:
            for sym in batch:
                try:
                    if sym in data.columns.get_level_values(0):
                        s = data[sym]["Close"].dropna()
                        if not s.empty:
                            price_map[sym] = s
                except Exception:
                    continue
        time.sleep(1.5)
    return price_map


def build_snapshot() -> dict:
    constituents = fetch_constituents()
    if len(constituents) < MIN_VALID_CONSTITUENTS:
        raise RuntimeError(
            f"Fetched only {len(constituents)} constituents (< {MIN_VALID_CONSTITUENTS}); "
            "aborting overwrite to prevent false constituent removal alerts."
        )

    prev_tickers, prev_stock_map, prev_changes = load_previous_snapshot()
    current_tickers = {c["symbol"] for c in constituents}

    today_str = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    # Avoid false diffs when migrating from a tiny seed dataset (< 450 stocks)
    if len(prev_tickers) >= MIN_VALID_CONSTITUENTS:
        added_tickers = sorted(current_tickers - prev_tickers)
        removed_tickers = sorted(prev_tickers - current_tickers)
    else:
        added_tickers = []
        removed_tickers = []

    added_set = set(added_tickers)

    yf_to_meta: dict[str, dict] = {}
    yf_symbols: list[str] = []

    for item in constituents:
        yf_sym = item["symbol"].replace(".", "-")
        yf_to_meta[yf_sym] = item
        yf_symbols.append(yf_sym)

    price_map = download_history_batched(yf_symbols)

    stocks: list[dict] = []
    latest_market_date: pd.Timestamp | None = None

    for yf_sym, meta in yf_to_meta.items():
        series = price_map.get(yf_sym)
        if series is None or len(series) < 2:
            continue

        series = series.sort_index()
        series.index = pd.to_datetime(series.index).tz_localize(None)

        latest_dt = series.index[-1]
        if latest_market_date is None or latest_dt > latest_market_date:
            latest_market_date = latest_dt

        latest_close = float(series.iloc[-1])
        prev_close = float(series.iloc[-2])
        if latest_close <= 0 or prev_close <= 0:
            continue

        change_1d = round(((latest_close / prev_close) - 1.0) * 100.0, 2)
        change_1m = pct_change_from_date(series, latest_dt - pd.DateOffset(months=1))
        change_3m = pct_change_from_date(series, latest_dt - pd.DateOffset(months=3))
        change_6m = pct_change_from_date(series, latest_dt - pd.DateOffset(months=6))
        change_12m = pct_change_from_date(series, latest_dt - pd.DateOffset(months=12))

        prev_year_series = series[series.index.year < latest_dt.year]
        if not prev_year_series.empty:
            ytd_base = float(prev_year_series.iloc[-1])
            change_ytd = round(((latest_close / ytd_base) - 1.0) * 100.0, 2) if ytd_base > 0 else None
        else:
            change_ytd = None

        ma520 = None
        ma520_diff_pct = None
        above_ma520 = None
        if len(series) >= 520:
            ma520_val = float(series.iloc[-520:].mean())
            if ma520_val > 0:
                ma520 = round(ma520_val, 2)
                ma520_diff_pct = round(((latest_close / ma520_val) - 1.0) * 100.0, 2)
                above_ma520 = latest_close >= ma520_val

        symbol = meta["symbol"]
        status = "added" if symbol in added_set else "active"

        stocks.append(
            {
                "symbol": symbol,
                "name": meta["name"],
                "sector": meta["sector"],
                "close": round(latest_close, 2),
                "change_1d_pct": change_1d,
                "change_1m_pct": change_1m,
                "change_3m_pct": change_3m,
                "change_6m_pct": change_6m,
                "change_12m_pct": change_12m,
                "change_ytd_pct": change_ytd,
                "ma520": ma520,
                "ma520_diff_pct": ma520_diff_pct,
                "above_ma520": above_ma520,
                "status": status,
            }
        )

    if len(stocks) < MIN_VALID_CONSTITUENTS:
        raise RuntimeError(
            f"Only {len(stocks)} valid quotes downloaded (< {MIN_VALID_CONSTITUENTS}); "
            "aborting overwrite to protect cached data."
        )

    # Preserve removed stocks from the previous snapshot with status="removed"
    for rem_sym in removed_tickers:
        old_entry = dict(prev_stock_map.get(rem_sym, {}))
        if old_entry:
            old_entry["status"] = "removed"
            old_entry["removed_at"] = today_str
            stocks.append(old_entry)

    stocks.sort(key=lambda x: x["symbol"])

    active_stocks = [s for s in stocks if s.get("status") != "removed"]
    period_keys = {
        "1d": "change_1d_pct",
        "1m": "change_1m_pct",
        "3m": "change_3m_pct",
        "6m": "change_6m_pct",
        "12m": "change_12m_pct",
        "ytd": "change_ytd_pct",
    }
    leaders = {}
    for label, field in period_keys.items():
        valid = [s for s in active_stocks if s.get(field) is not None]
        if valid:
            best = max(valid, key=lambda x: x[field])
            leaders[label] = {
                "symbol": best["symbol"],
                "name": best["name"],
                "close": best["close"],
                "pct": best[field],
                "above_ma520": best["above_ma520"],
            }

    # Keep previous constituent_changes if today had no new changes and previous changes are recent,
    # or record today's fresh diff whenever changes occur.
    if added_tickers or removed_tickers:
        constituent_changes = {
            "checked_at": today_str,
            "added": added_tickers,
            "removed": removed_tickers,
        }
    elif prev_changes and len(prev_tickers) >= MIN_VALID_CONSTITUENTS:
        constituent_changes = {
            "checked_at": today_str,
            "added": prev_changes.get("added", []),
            "removed": prev_changes.get("removed", []),
        }
    else:
        constituent_changes = {
            "checked_at": today_str,
            "added": [],
            "removed": [],
        }

    return {
        "updated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "market_date": latest_market_date.strftime("%Y-%m-%d") if latest_market_date else None,
        "count": len(active_stocks),
        "constituent_changes": constituent_changes,
        "leaders": leaders,
        "stocks": stocks,
    }


def main() -> None:
    snapshot = build_snapshot()
    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    with OUTPUT_PATH.open("w", encoding="utf-8") as f:
        json.dump(snapshot, f, ensure_ascii=False, separators=(",", ":"))
    print(
        f"Wrote {snapshot['count']} active stocks to {OUTPUT_PATH} "
        f"(added={snapshot['constituent_changes']['added']}, "
        f"removed={snapshot['constituent_changes']['removed']})"
    )


if __name__ == "__main__":
    main()
