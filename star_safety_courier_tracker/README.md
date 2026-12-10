# STAR SAFETY HUB — Courier Tracking Dashboard

## What this Phase 1 app does
- Uploads the existing `Courier List.xlsx` workbook and lets you select a worksheet.
- Auto-detects columns matching the provided Bill GR format, with manual mapping controls.
- Shows searchable/filterable shipment records and identifies missing or non-standard GR references.
- Exports the filtered records to a new Excel tracking report.
- Opens carrier tracking pages where a carrier URL is configured.
- Can retrieve tracking statuses through an AfterShip API key when a carrier and tracking reference are supported.

## Important limitation
The workbook includes a `Transport` and `GR No.` column, but some rows use text values such as `porter` or `Receving` rather than a shipment tracking number. Those cannot be automatically tracked as a parcel unless a valid booking/consignment ID is supplied. A carrier name alone is not a tracking number.

Live status retrieval requires an AfterShip account/API key (or a separately implemented carrier integration). The app does not fabricate statuses. Carrier mappings and API compatibility should be validated with sample shipments before production rollout. Provider usage charges/limits may apply.

## Run locally with Docker
1. Install Docker Desktop.
2. Extract this ZIP into a folder.
3. Open a terminal in that folder and run:
   ```bash
   docker compose up --build -d
   ```
4. Open `http://localhost:8501` in your browser.
5. Upload `Courier List.xlsx`.

To stop:
```bash
docker compose down
```

## Run without Docker
Requires Python 3.11+:
```bash
pip install -r requirements.txt
streamlit run app.py
```

## Automated tracking
Enter your AfterShip API key in the sidebar, upload the workbook, then click **Check / refresh shipment statuses**. Keep the key private. For recurring background refresh, server deployment, login/access control, alert emails, or scheduled polling, Phase 2 should add a persistent database, scheduler, and authenticated access.

## Current carrier link support
Blue Dart, DTDC, FedEx, DHL, Delhivery, Trackon, Professional Courier, VRL, Om Logistics, TCI Freight and Porter. Links open carrier sites; exact tracking forms may need manual entry.
