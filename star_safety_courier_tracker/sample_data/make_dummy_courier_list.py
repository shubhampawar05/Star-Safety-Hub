"""Generate a fake Courier List workbook for testing the tracker. All data is made up."""
import random
from datetime import date, timedelta
from pathlib import Path
import pandas as pd

random.seed(42)
customers = ["Apex Engineering Pvt Ltd", "Bharat Steel Works", "Coastal Chemicals", "Deccan Infra Projects",
             "Evergreen Pharma", "Fortune Builders", "Galaxy Auto Components", "Horizon Textiles",
             "Indus Power Systems", "Jaya Constructions", "Kaveri Foods", "Lotus Hospitals"]
stations = [("Pune", "Maharashtra"), ("Mumbai", "Maharashtra"), ("Nagpur", "Maharashtra"), ("Bengaluru", "Karnataka"),
            ("Hyderabad", "Telangana"), ("Chennai", "Tamil Nadu"), ("Ahmedabad", "Gujarat"), ("Surat", "Gujarat"),
            ("Indore", "Madhya Pradesh"), ("Delhi", "Delhi"), ("Kolkata", "West Bengal"), ("Jaipur", "Rajasthan")]
carriers = {"Blue Dart": lambda: str(random.randint(10**10, 10**11 - 1)),
            "DTDC": lambda: "D" + str(random.randint(10**8, 10**9 - 1)),
            "Delhivery": lambda: str(random.randint(10**12, 10**13 - 1)),
            "Trackon": lambda: str(random.randint(10**9, 10**10 - 1)),
            "Professional Courier": lambda: "PUN" + str(random.randint(10**7, 10**8 - 1)),
            "VRL": lambda: str(random.randint(10**7, 10**8 - 1)),
            "Om Logistics": lambda: str(random.randint(10**6, 10**7 - 1)),
            "TCI Feright": lambda: str(random.randint(10**8, 10**9 - 1)),
            "FedEx": lambda: str(random.randint(10**11, 10**12 - 1)),
            "Shree Maruti": lambda: "SM" + str(random.randint(10**6, 10**7 - 1))}  # unmapped carrier on purpose

def make_rows(n, start, bill_start):
    rows = []
    for i in range(n):
        d = start + timedelta(days=i // 2)
        city, state = random.choice(stations)
        carrier = random.choice(list(carriers))
        gr = carriers[carrier]()
        r = random.random()
        if r < 0.07: carrier, gr = "Porter", "porter"          # local delivery, no docket
        elif r < 0.13: gr = "Receving"                         # typo used in the real sheet
        elif r < 0.18: gr = None                               # GR not filled yet
        rows.append({"Date": d, "Vch/Bill No": f"SSH/26-27/{bill_start + i:04d}",
                     "Particulars": random.choice(customers),
                     "Order No.": f"PO-{random.randint(1000, 9999)}", "Order Date": d - timedelta(days=random.randint(2, 10)),
                     "Place of Supply": state, "Station": city, "Transport": carrier, "GR No.": gr,
                     "GR Date": d + timedelta(days=random.randint(0, 1)) if gr not in (None, "porter", "Receving") else None})
    return pd.DataFrame(rows)

out = Path(__file__).with_name("Dummy Courier List.xlsx")
with pd.ExcelWriter(out, engine="openpyxl", date_format="DD-MM-YYYY", datetime_format="DD-MM-YYYY") as w:
    make_rows(40, date(2026, 11, 3), 101).to_excel(w, sheet_name="Nov 2026", index=False)
    make_rows(20, date(2026, 12, 1), 141).to_excel(w, sheet_name="Dec 2026", index=False)
print(out)
