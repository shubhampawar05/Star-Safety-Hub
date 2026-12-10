import io, os, re, time
from datetime import datetime
import pandas as pd
import requests
import streamlit as st

st.set_page_config(page_title="STAR SAFETY HUB | Courier Tracker", page_icon="📦", layout="wide")
BRAND = "#069494"
st.markdown(f"""<style>
.stApp {{ background: #f7f9fb; }}
h1, h2, h3 {{ color: #17313b; }}
div[data-testid="stMetric"] {{ background: white; padding: 16px; border: 1px solid #e7ecef; border-radius: 12px; }}
div.stButton > button {{ background: {BRAND}; color: white; border-radius: 8px; border: 0; }}
</style>""", unsafe_allow_html=True)

ALIASES = {
    "Date": ["date", "dispatch date", "bill date"],
    "Vch/Bill No": ["vch/bill no", "bill no", "invoice no", "invoice number", "voucher no"],
    "Particulars": ["particulars", "customer", "customer name", "consignee"],
    "Order No.": ["order no.", "order no", "po no", "purchase order"],
    "Order Date": ["order date", "po date"],
    "Place of Supply": ["place of supply", "state"],
    "Station": ["station", "destination", "city"],
    "Transport": ["transport", "courier", "transporter", "carrier"],
    "GR No.": ["gr no.", "gr no", "tracking no", "tracking number", "awb", "awb no", "consignment no", "docket no"],
    "GR Date": ["gr date", "dispatch date", "booking date"],
}
CARRIER_SLUGS = {
    "bluedart": "bluedart", "blue dart": "bluedart",
    "dtdc": "dtdc", "fedex": "fedex", "dhl": "dhl",
    "delhivery": "delhivery", "trackon": "trackon",
    "professional courier": "professional-courier",
    "vrl": "vrl-logistics", "om logistics": "om-logistics",
    "tci freight": "tci-freight", "tci feright": "tci-freight",
    "tci": "tci-freight", "porter": "porter",
}
TRACKING_URLS = {
    "bluedart": "https://www.bluedart.com/tracking",
    "dtdc": "https://www.dtdc.in/tracking.asp",
    "fedex": "https://www.fedex.com/fedextrack/",
    "dhl": "https://www.dhl.com/in-en/home/tracking.html",
    "delhivery": "https://www.delhivery.com/tracking",
    "trackon": "https://trackon.in/",
    "professional-courier": "https://www.tpcindia.com/",
    "vrl-logistics": "https://www.vrlgroup.in/",
    "om-logistics": "https://www.omlogistics.co.in/",
    "tci-freight": "https://www.tcifreight.in/",
    "porter": "https://porter.in/",
}
def norm(x): return re.sub(r"[^a-z0-9]+", " ", str(x or "").lower()).strip()
def col_for(df, target):
    normalized = {norm(c): c for c in df.columns}
    for a in ALIASES.get(target, [target.lower()]):
        if norm(a) in normalized: return normalized[norm(a)]
    return None
def clean(v):
    if pd.isna(v): return ""
    if isinstance(v, (float,)) and v.is_integer(): return str(int(v))
    return str(v).strip()
def carrier_key(value):
    n = norm(value)
    for key in CARRIER_SLUGS:
        if key in n: return key
    return ""
def track_public_page(carrier, number):
    """Best-effort no-key check. Most courier portals are dynamic and may block this."""
    key = carrier_key(carrier)
    url = TRACKING_URLS.get(CARRIER_SLUGS.get(key, ""), "")
    if not url:
        return "Unable to Check", "No public tracking page configured for this courier."
    headers = {"User-Agent": "Mozilla/5.0 (compatible; STAR-SAFETY-HUB-Tracker/1.0)"}
    try:
        # Different portals use different query parameter names; try common public-page patterns.
        response = requests.get(url, params={"tracking_number": number, "awb": number, "docket": number},
                                headers=headers, timeout=12, allow_redirects=True)
        if response.status_code in (401, 403, 429):
            return "Unable to Check", f"Courier portal blocked automated access (HTTP {response.status_code})."
        if not response.ok:
            return "Unable to Check", f"Courier page returned HTTP {response.status_code}."
        page = re.sub(r"<[^>]+>", " ", response.text)
        page = re.sub(r"\s+", " ", page).lower()
        # Never infer a status from a generic homepage; the exact docket must be present.
        if number.lower() not in page:
            return "Unable to Check", "Portal did not return this docket's tracking result. It may require JavaScript or a form submission."
        patterns = [
            (r"out for delivery|out-for-delivery", "Out for Delivery"),
            (r"delivered successfully|shipment delivered|delivered", "Delivered"),
            (r"in transit|in-transit|on the way|dispatched", "In Transit"),
            (r"returned to sender|return to origin|rto", "Returned"),
            (r"delivery attempted|attempted delivery", "Delivery Attempted"),
            (r"exception|undelivered|delivery failed", "Exception"),
            (r"booked|shipment picked up|picked up|manifested", "Booked"),
        ]
        for pattern, status in patterns:
            if re.search(pattern, page):
                return status, "Status text detected on the public courier page; please verify if it looks unexpected."
        return "Unable to Check", "Docket page opened, but no recognizable shipment status was found."
    except requests.RequestException as e:
        return "Unable to Check", f"Could not access courier page: {str(e)[:120]}"

def track_aftership(api_key, slug, number):
    headers = {"aftership-api-key": api_key, "Content-Type": "application/json"}
    root = "https://api.aftership.com/tracking/2024-04"
    try:
        r = requests.get(f"{root}/trackings/{slug}/{requests.utils.quote(number, safe='')}", headers=headers, timeout=18)
        if r.status_code == 404:
            create = requests.post(f"{root}/trackings", headers=headers,
                json={"tracking": {"slug": slug, "tracking_number": number}}, timeout=18)
            if create.status_code in (200, 201):
                r = requests.get(f"{root}/trackings/{slug}/{requests.utils.quote(number, safe='')}", headers=headers, timeout=18)
            elif create.status_code == 409:
                r = requests.get(f"{root}/trackings/{slug}/{requests.utils.quote(number, safe='')}", headers=headers, timeout=18)
            else:
                return "Tracking setup needed", f"API returned {create.status_code}"
        if not r.ok: return "Tracking unavailable", f"API returned {r.status_code}"
        data = r.json().get("data", {}).get("tracking", {})
        status = data.get("tag") or data.get("subtag_message") or data.get("subtag") or "Pending"
        checkpoints = data.get("checkpoints") or []
        latest = ""
        if checkpoints:
            cp = checkpoints[-1]
            latest = " | ".join(str(cp.get(k) or "") for k in ("checkpoint_time", "message", "location") if cp.get(k))
        return status.replace("_", " ").title(), latest or data.get("subtag_message", "")
    except requests.RequestException as e:
        return "Tracking unavailable", str(e)[:160]
    except Exception as e:
        return "Tracking unavailable", str(e)[:160]

st.title("📦 STAR SAFETY HUB — Courier Tracking")
st.caption("Upload your existing Bill GR workbook, review shipment status, and export a tracking report.")
with st.sidebar:
    st.header("Tracking settings")
    api_key = st.text_input("AfterShip API key (optional)", type="password", help="Required for automated status retrieval. Get a key from your AfterShip account.")
    st.caption("Without an API key, the app provides shipment records and carrier tracking links, but cannot confirm live statuses.")
    st.divider()
    st.markdown("**Supported carrier labels**")
    st.caption("Blue Dart, DTDC, FedEx, DHL, Delhivery, Trackon, Professional Courier, VRL, Om Logistics, TCI Freight and Porter. Actual tracking availability depends on the carrier/API.")
uploaded = st.file_uploader("Upload your Courier List Excel file (.xlsx)", type=["xlsx"])
if not uploaded:
    st.info("Start by uploading the same Excel workbook you currently use.")
    st.stop()

try:
    xls = pd.ExcelFile(uploaded)
    sheet = st.selectbox("Select worksheet", xls.sheet_names, index=0)
    df = pd.read_excel(uploaded, sheet_name=sheet, dtype=object)
except Exception as e:
    st.error(f"Could not read this Excel file: {e}")
    st.stop()

if df.empty:
    st.warning("The selected worksheet has no rows.")
    st.stop()

mapping = {target: col_for(df, target) for target in ALIASES}
required = ["Transport", "GR No."]
missing = [x for x in required if mapping[x] is None]
if missing:
    st.warning("Could not automatically identify: " + ", ".join(missing) + ". Please map the columns below.")
with st.expander("Check / adjust Excel column mapping", expanded=bool(missing)):
    choices = ["— Not available —"] + list(df.columns)
    for target in ALIASES:
        default = mapping[target]
        idx = choices.index(default) if default in choices else 0
        selected = st.selectbox(target, choices, index=idx, key="map_"+target)
        mapping[target] = None if selected == choices[0] else selected

work = pd.DataFrame()
for target, source in mapping.items():
    work[target] = df[source] if source is not None else ""
work["Source Row"] = range(2, len(work)+2)
work["Transport"] = work["Transport"].map(clean)
work["GR No."] = work["GR No."].map(clean)
work["Carrier Key"] = work["Transport"].map(carrier_key)
work["Tracking Status"] = "Not checked"
work["Latest Update"] = ""
work["Tracking Link"] = work["Carrier Key"].map(lambda key: TRACKING_URLS.get(CARRIER_SLUGS.get(key, ""), ""))
work["Tracking Reference Check"] = work.apply(
    lambda r: "Missing GR No." if not r["GR No."] or norm(r["GR No."]) in ("receving", "receiving", "pending", "na", "n a", "porter") else
    ("Carrier not mapped" if not r["Carrier Key"] else "Ready to check"), axis=1)

valid = work[(work["GR No."] != "") & (~work["GR No."].map(lambda x: norm(x) in ("receving","receiving","pending","na","n a","porter")))]
if api_key:
    st.caption("Automated tracking uses the AfterShip API. Only eligible tracking numbers will be checked; repeated checks may count toward your provider's limits.")
    if st.button("🔄 Check / refresh shipment statuses", type="primary"):
        bar = st.progress(0, text="Checking shipments…")
        indices = list(valid.index)
        for i, idx in enumerate(indices):
            row = work.loc[idx]
            key = row["Carrier Key"]
            if not key:
                work.at[idx, "Tracking Status"] = "Carrier not mapped"
                work.at[idx, "Latest Update"] = "Use the carrier website or configure a supported carrier slug."
            else:
                status, latest = track_aftership(api_key, CARRIER_SLUGS[key], row["GR No."])
                work.at[idx, "Tracking Status"] = status
                work.at[idx, "Latest Update"] = latest
            bar.progress((i+1)/max(1,len(indices)), text=f"Checked {i+1} of {len(indices)}")
        bar.empty()
        st.session_state["tracked_work"] = work.copy()
        st.success("Tracking check finished. Review unavailable or unmapped rows separately.")
if "tracked_work" in st.session_state and api_key:
    cached = st.session_state["tracked_work"]
    if len(cached) == len(work):
        work["Tracking Status"] = cached["Tracking Status"]
        work["Latest Update"] = cached["Latest Update"]

# No-key mode: best-effort public-page check. Many carrier pages do not expose results to automated requests.
if not api_key:
    work["Tracking Status"] = work["Tracking Reference Check"].map({
        "Missing GR No.": "Needs tracking reference",
        "Carrier not mapped": "Unable to Check",
        "Ready to check": "Not checked"
    }).fillna("Not checked")
    st.subheader("Automatic tracking (no API key)")
    st.caption("The app will attempt a public-page check for each docket. Courier websites may block automated access or require JavaScript; those cases will be marked Unable to Check, never guessed as delivered.")
    if st.button("🔄 Try automatic status check", type="primary"):
        bar = st.progress(0, text="Checking public courier pages…")
        for i, idx in enumerate(list(work.index)):
            row = work.loc[idx]
            number = clean(row.get("GR No.", ""))
            if work.at[idx, "Tracking Reference Check"] == "Missing GR No.":
                work.at[idx, "Tracking Status"] = "Needs tracking reference"
                work.at[idx, "Latest Update"] = "GR/AWB number is missing in the Excel file."
            elif not row.get("Carrier Key"):
                work.at[idx, "Tracking Status"] = "Unable to Check"
                work.at[idx, "Latest Update"] = "Courier name is not mapped to a public tracking page."
            else:
                status, latest = track_public_page(row.get("Transport", ""), number)
                work.at[idx, "Tracking Status"] = status
                work.at[idx, "Latest Update"] = latest
            bar.progress((i+1)/max(1, len(work)), text=f"Attempted {i+1} of {len(work)}")
        bar.empty()
        st.session_state["public_checked_work"] = work.copy()
        st.success("Automatic check attempt finished. Some couriers may block no-key tracking.")
    if "public_checked_work" in st.session_state and len(st.session_state["public_checked_work"]) == len(work):
        cached = st.session_state["public_checked_work"]
        work["Tracking Status"] = cached["Tracking Status"]
        work["Latest Update"] = cached["Latest Update"]

status_col = work["Tracking Status"].astype(str).str.lower()
c1,c2,c3,c4 = st.columns(4)
c1.metric("Total records", f"{len(work):,}")
c2.metric("Tracking references present", f"{(work['Tracking Reference Check'] != 'Missing GR No.').sum():,}")
c3.metric("Delivered", int(status_col.str.contains("deliver").sum()))
c4.metric("Needs attention", int((work["Tracking Status"].isin(["Needs tracking reference","Manual tracking required","Tracking unavailable","Carrier not mapped"])).sum()))
st.divider()
left,right = st.columns([2,1])
with left:
    search = st.text_input("Search invoice, customer, destination, courier or GR number")
with right:
    carriers = ["All"] + sorted([x for x in work["Transport"].dropna().unique() if str(x).strip()])
    carrier_filter = st.selectbox("Filter transporter", carriers)
filtered = work.copy()
if search:
    mask = filtered.astype(str).apply(lambda col: col.str.contains(search, case=False, na=False)).any(axis=1)
    filtered = filtered[mask]
if carrier_filter != "All":
    filtered = filtered[filtered["Transport"] == carrier_filter]
display_cols = [c for c in ["Date","Vch/Bill No","Particulars","Order No.","Station","Transport","GR No.","GR Date","Tracking Status","Latest Update","Tracking Reference Check","Tracking Link"] if c in filtered.columns]
st.dataframe(filtered[display_cols], use_container_width=True, hide_index=True, column_config={
    "Tracking Link": st.column_config.LinkColumn("Carrier tracking page", display_text="Open tracking")
})
csv = filtered[display_cols].copy()
for c in ["Date","Order Date","GR Date"]:
    if c in csv.columns: csv[c] = csv[c].astype(str)
out = io.BytesIO()
with pd.ExcelWriter(out, engine="openpyxl") as writer:
    csv.to_excel(writer, index=False, sheet_name="Tracking Report")
    pd.DataFrame([{"Generated At": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
                   "Source Worksheet": sheet, "Records in report": len(csv),
                   "Automatic tracking": "AfterShip API enabled" if api_key else "Best-effort public-page check (no API key; may be blocked)"}]).to_excel(writer, index=False, sheet_name="Report Info")
st.download_button("⬇️ Download tracking report (Excel)", data=out.getvalue(),
                   file_name="STAR_SAFETY_HUB_Courier_Tracking.xlsx",
                   mime="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
st.caption("No-key mode attempts a best-effort check of public courier pages. Many portals require JavaScript, form submission, CAPTCHA, or official API access; these are marked Unable to Check rather than guessing a status. For reliable automatic tracking across all couriers, official API access may be required.")
