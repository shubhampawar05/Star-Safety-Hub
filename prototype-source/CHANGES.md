# Simpler PO page, and Projects is now Clients: 30 Dec 2026

On the branch `simpler-po-page-clients-30dec`. `index.html` includes these changes.

- **Buy-in items tab removed** from PO to Invoice. Each PO still has its own "Buy-in items" section to place and receive orders. Late and to-buy items still show on the Dashboard and in alerts, and open the PO.
- **Raw material orders removed** from the PO page, with the tick box "We will buy raw material for this PO" and its sample data.
- **Advance payment removed** from the PO page, with the proforma invoice, the advance step and the advance taken off the invoice.
- **Projects is now called Clients** everywhere: the tab, page, search and buttons.

# A PO in a project shows its lead history too: 17 Dec 2026

- The Steps of a PO now start with one **Lead** step, above "PO received". Its "Details" has everything from before the PO: requirement, meetings, samples, trial, quotation and approvals.
- A repeat PO has no lead of its own, so its Lead step says which PO was the first one and links to it.

# Invoice to Payment: record payments, late by the PO's own terms: 17 Dec 2026

On the branch `simple-project-page-17dec`. `index.html` includes these changes.

- **Record payment.** An invoice now has "Record payment": date, amount received, TDS cut, late penalty cut and bank reference. It shows what is left before saving. A part payment is fine. It cannot be more than the balance, in the future, or before the invoice. Saving has "Undo". The invoice keeps a list of its payments and who entered them. When everything is delivered and paid, the PO shows "Paid".
- **Late follows the PO.** An invoice is late after the payment terms of its PO, for example 30 days after delivery. If the PO has no terms, it is late 45 days after the invoice. Before, it was always 45 days. Payments shows the due date, and the filter "Over 45 days" is now "Late". The Dashboard and alerts use the same rule.
- **Tracking.** "Refresh tracking" on a parcel (a sample check in the prototype). A delivery date cannot be in the future or before dispatch.
- Amounts with paise add up correctly in the totals.
- Not built yet, from the PRD: one payment split over many invoices, import from Busy, profit for each PO, and reports.

# Production sheet: final picture, versions and print history: 17 Dec 2026

On the branch `simple-project-page-17dec`. `index.html` includes these changes.

- **Final picture on the sheet.** A vest uses its drawing from the vest designer. Any other item uses an uploaded picture. "Draw the vest" also works from the sheet itself. A sheet with no picture cannot be printed. It can be opened to look at, and shows "Add final picture".
- **Versions.** "Change sheet" edits the picture and the details (fabric, tape, pockets, logo). It asks who wanted the change and why, and saves a new version. Quantity, sizes and dates stay as on the PO. A sheet can be changed until production is finished.
- **Print history.** Each print saves who printed, when, and which version. The same line is on the paper. "See this sheet" opens exactly what was printed. Old versions can be seen but not printed.
- If the sheet changed after the last print, the PO page says in red which version the floor has.
- The PO history and Documents show the prints and changes too.
- A browser cannot tell if the print was cancelled, so the message after printing has "I did not print" to take the entry out.
- Samples: PO-4402 (changed and printed again), PO-4419 (changed, new version not printed), PO-4477 (not printed yet), PO-4436 and PO-4471 (no picture yet).

# PO to Invoice: full quantity, invoice typed from Busy, advance payment: 17 Dec 2026

On the branch `simple-project-page-17dec`. `index.html` includes these changes. Some of this is not in the PRD, on purpose.

- **An order goes out complete.** "Mark as packed" needs the full quantity of every item, and says how many are short or too many. An order for many sites is still packed site by site.
- **The invoice is typed by hand from Busy:** number, date and total with GST. It can be typed while packing or while dispatching, and is needed to dispatch. One number cannot be used twice. The payment uses this total, not the PO value.
- **Advance payment (rare).** A PO page has "Add proforma invoice" for a customer who pays before we start, then "Mark advance received". The advance is taken off the final invoice. A missing advance shows on the PO, the project, the queue, the dispatch form and the Dashboard, but production does not wait for it. Samples: PO-4478 (not received) and PO-4431 (received).
- **Dispatched POs stay in Purchase orders.** New filters: Packed and Dispatched. The PO page also opens after dispatch, with its invoice.
- A packed PO says "Packed". A PO for many sites says "2 of 3 sites packed" until all are packed.
- A PO with only buy-in items skips the production queue.
- The customer PO number is optional.
- **Raw material orders, only for a PO that needs them.** Tick "We will buy raw material for this PO" while saving the PO. Its page then has a list of supplier POs for fabric, tape and other material: party, quantity, amount, dates and file, then "Mark received" with the bill number. They also show in the PO history and in Documents. Production does not wait for them. Samples: PO-4402 and PO-4419.
- Only one PO is in production at a time. This was confirmed and has not changed.

# A simpler project page: 17 Dec 2026

On the branch `simple-project-page-17dec`. `index.html` includes these changes. This replaces the project page layout described below.

- **The project page is a short list.** Each PO is one row: item, delivery date, and where it is now. Ongoing POs are first, then completed POs.
- **Click a PO to see only that PO:** its next step, contact, delivery address and steps. The button at the top goes back to the customer.
- Contacts, delivery addresses, documents, invoices and payments, and the history before the first order are under "Customer details". Each opens on its own.
- The five number boxes are gone. The order value and the amount still to receive are under the customer's name.
- A PO that is past its delivery date and not dispatched yet says so in red in its row.
- Each PO and each part has its own link, such as `#/lead/L10/PO-4402`, and the browser's Back button works.

# Each PO shows its own contact and address: 17 Dec 2026

On the branch `simple-project-page-17dec`. `index.html` includes these changes.

- On the project page, **each PO box shows its own contact person and delivery address.** Two POs of one customer can have different ones.
- The contact of an ongoing PO can be changed there. The address can be changed until the PO is packed.
- Until a contact or address is chosen for a PO, the first one saved for the customer is used.
- The side cards are now "All contacts" and "All delivery addresses". Each one says which POs it is for. Documents say it too.
- "Next step" says which PO it is about.
- The PO upload form asks for the contact and the delivery address. Packing starts with the address chosen for the PO, and the PO page shows the contact.
- Sample: the two POs of Ridge Mining now have different contacts and addresses.

# More sample projects: 17 Dec 2026

On the branch `simple-project-page-17dec`. `index.html` includes these changes.

- **13 new sample customers on the Projects page**, one for each situation a project can be in:
  - Redstone Foundry: one order, complete, nothing ongoing
  - Silverpeak Textiles: seven orders, all complete
  - Stonebridge Roads: first PO saved today, not in the production queue
  - Lakeview Dairy: packed, not dispatched
  - Amber Glass Works: delivered, payment not due yet
  - Cedar Paper Mills: delivered, payment over 45 days
  - Maple Auto Parts: delivered, part of the payment received
  - Tidewater Shipyard: our items are made, waiting for buy-in items
  - Falcon Airfield Services: one PO for three sites, at three different steps
  - Granite Quarries: three orders ongoing together (one late on the way), one complete
  - Brightway Couriers: buy-in items only, nothing to make
  - Oakline Packaging: order past its delivery date, and an earlier one paid with a late penalty
  - Harvest Agro Foods: one PO for two sites, complete
- The same samples show in Purchase orders, Production queue, Buy-in items, Dispatch, Tracking and Payments.
- An order with only buy-in items now says "Nothing to make · waiting for buy-in items".
- The sample order of ABC Limited now has a value.

# Ongoing and completed orders are separate: 17 Dec 2026

On the branch `fix-lead-stages-17dec`. `index.html` includes these changes. This replaces the single long project timeline described below.

- The project page has three separate parts: **Ongoing orders**, **Completed orders** (delivered and fully paid) and **Before the first order** (the lead history).
- Each order has its own box, and only one box is open at a time, so the activities of two orders are never mixed.
- A finished step shows one line, such as "Dispatched · TCI · LR 171702116 · 24 Oct 2026", with a Details link. The current step, and any late step, is open.
- A closed ongoing order shows a small progress bar and what is happening now. Late work is in red.
- Uploaded files say which order they belong to.
- The status beside the customer's name is now "1 ongoing" or "All orders complete". The projects list counts orders the same way.

# A project is one page: 17 Dec 2026

On the branch `fix-lead-stages-17dec`. `index.html` includes these changes.

- **The five project tabs are gone.** The project page now has one timeline, like the lead page. Contacts, documents and delivery addresses are beside it, and all invoices and payments are below it.
- The timeline has a part for the lead and a part for each order. The newest order is open; the others show one line and open with "Show steps". After five orders, the older ones go under "Earlier orders".
- **Each order has six steps:** PO received, Production, Packed, Dispatched, Delivered, Payment. Production stages, buy-in items, parcels, transporter updates, files and invoices appear in their own step.
- An order for several sites shows each parcel and invoice, for example "1 of 2 sites packed".
- A late delivery, or a payment over 45 days, shows in red even when the order is closed up.
- With more than one order, "Log activity" asks which order it is about.
- Fixed: a delivered order that was sent in parts showed "Waiting" on the project page.
- Old links to a tab, such as `/docs`, open the page.

# Vest designer on the lead: 17 Dec 2026

On the branch `fix-lead-stages-17dec`. `index.html` includes these changes.

- **The customise software is now part of the lead page.** "Design vest" is in the Sample sent step and in the Documents card, for leads that have a vest or reflective jacket.
- Choose the vest colour, binding, tape, pattern, closure, pockets, logo places, D-ring and walkie-talkie holder, and see the front and back change. Add the customer's logo and a text on the back. The first choices come from the requirement.
- **A saved design goes everywhere by itself:** the timeline (with the picture), the lead's documents, the Documents page, new sample sheets, TDS and quotations (details and picture), the PO lines and the production sheet. Documents already saved do not change.
- The design has its own page to print, with a place for the customer to sign, and the picture can be downloaded.
- The 88 pictures (25 MB) were traced into one drawing of a few KB. Pockets now follow the vest colour, colour names match the drawing, and the D-ring, holder and logos can be used together.
- Fixed: a quotation copied the vest's TDS details onto other products, such as an FR coverall.
- Only vests for now. There are no drawings for coveralls, trousers or jackets with sleeves.

# One page for a lead, with a full timeline: 17 Dec 2026

On the branch `fix-lead-stages-17dec`. `index.html` includes these changes.

- **A lead no longer has the Overview, Activity and Documents tabs.** Everything is on one page. Projects keep their tabs.
- **The timeline goes step by step**, from New to PO received. Each step shows what happened in it, oldest first: the requirement and inquiry, meetings, calls, samples, files, approvals and quotations, with date and person. The current step is marked "Now".
- **Each step still to come has its own button**, such as Log meeting, Create sample sheet or Create quotation.
- A step that was passed with nothing recorded, or with an approval still pending, says so. A lost lead ends with Lost and the reason.
- Work logged late, with an earlier date, goes into its own step. Future dates show "(planned)". A step with more than 8 entries shows the last 5 and a button for the rest.
- Contacts and the list of all documents stay beside the timeline, or below it on a phone.
- The sample leads now have a full history.

# Lead stages and follow-ups fixed: 17 Dec 2026

On the branch `fix-lead-stages-17dec`. `index.html` includes these changes.

- **The lead stage moves by itself when work is logged.** Meeting or site visit: Meeting done. Sample sent: Sample sent. Trial started: Trial running. First approval: Approvals. Quotation made, uploaded or sent: Quoted. Price discussion: Negotiation. The form says so before saving.
- It only moves forward. Calls, WhatsApp, emails and meetings dated in the future do not move it.
- **The stage can be corrected by hand** on the lead page, forward or back, with Undo. The change is saved in the activity.
- New activity types: Trial started, Price discussion.
- **Follow-ups due** are worked out from the date, so a follow-up set for today or earlier always shows on the dashboard, in To do today, the bell, the menu count and the Leads filter.
- **Quoted needs a quotation.** With both approvals but no quotation, the lead stays in Approvals and the next step is "Make the quotation".

# UI/UX improvements: 16 Dec 2026

On the branch `ui-ux-improvements-16dec`. `index.html` includes these changes.

## Tracking in the payment phase: 16 Dec 2026

Once a parcel is dispatched, it is followed in Invoice to Payment, next to its payment.

- **New page: Invoice to Payment > Tracking** (`#/tracking`). It holds the list of dispatched parcels that used to be the "Dispatched" tab of Dispatch. Each parcel also shows how much is still to be received, and "Open payment" opens its invoice. The old address `#/dispatch/sent` opens this page.
- **Dispatch is now "Packing and dispatch"**, with only Ready to pack and Packed. After "Dispatch now" you land on that parcel in Tracking.
- **Payments:** a new Delivery column shows Delivered, In transit or how many days late, with the date. Clicking an invoice shows the full tracking timeline. Deductions moved under Received to make room. Search also finds an LR number or transporter.
- **Red count for late parcels** moved from PO to Invoice to Invoice to Payment.
- **Sample data:** the parcels already on the way now have their invoices in Payments, so the totals there are higher than before.

## Buy-in items: 16 Dec 2026

Tracks what we buy from other parties for a customer PO.

- **New page: PO to Invoice > Buy-in items** (`#/buyin`). Every bought item of every PO, with party, quantity, buying price, tentative date and status. Filters: To buy, On order, Late, Received, and by party.
- **On each PO:** a "Buy-in items" section with the same columns, only for that PO. It replaces the old "Mark ordered" and "Mark received" buttons.
- **Place order:** party, quantity, buying price, order date, tentative date, supplier PO file. Ordering less than needed keeps the rest in "To buy", so one item can be split between two parties.
- **Mark received:** quantity, date, supplier bill number and copy. A part delivery stays open with the pending quantity. The PO is ready to pack only when everything has come in.
- **Price tracking:** the last prices paid for the same item show while ordering, and each row says how much more or less it cost than last time.
- **Alerts:** late items, and items that will come after the customer's delivery date, show in red on the page, the menu, the bell and "To do today". Items not ordered yet show there too; Sales gets these for their own customers.
- **Mistakes:** an order can be changed or cancelled, and a wrong receipt removed, each with Undo for cancel and remove. Date changes are kept in the PO history.
- **Who sees what:** everyone sees buying prices, price history and the new Documents folder "Supplier PO and bill". Everyone can place, change and cancel orders and mark items received. The PO history saves who placed, changed, received or cancelled an order and who removed a receipt, with the old and new price, quantity, party and dates. The Details popup lists the changes to that order.

Not in the PRD yet: tentative date, part deliveries, this page, and price history.

## Same look on every page: 16 Dec 2026

- **Every table has the same footer.** It shows the count, and page buttons when there is more than one page. This now includes Products, Fabrics, and the shipments and payments inside a project.
- **Long lists inside a page** (activity, uploaded files, customer reminders, PO history, priority requests, change log) show 10 at a time. Items of one PO and BOQ lines stay in full, because they are read as one document with a total.
- **One name for one status.** "Ready to dispatch", "Ready for packing" and "Ready to pack" are now all "Ready to pack". "In queue" is now "Waiting".
- **One colour for one status** on every page: Not in queue amber, Waiting grey, In production, Packed and Dispatched blue, Ready to pack, Delivered and Paid green.
- **Documents** uses the same filter bar as the other lists.
- **Products and fabrics** has search, sorting and phone cards, and no longer gets cut off on the right.
- Table rows line up the same way everywhere, invoice numbers stay on one line, and add buttons all start with "+".
- Fixed: the screen could scroll away to blank on Products and fabrics.

## Long lists: 16 Dec 2026

Every list now works with 200 or more rows.

- **Pages.** Lists show 25 rows at a time with Previous, Next and page numbers below ("26–50 of 209 leads"). You can choose 25, 50 or 100 rows. Short lists show no page buttons. To do, reminders and packing show 6 to 10 at a time.
- **Sort.** Click a column name to sort, click again to reverse, and once more to go back to normal. On a phone or tablet, use the Sort box.
- **Search in the list.** Leads, Projects, Purchase orders, Production queue, Dispatch, Payments and Employees each have a search box.
- **Column names stay on top** while you scroll (screens 1280 px and wider).
- **Coming back** from a lead or PO returns to the same page, sort and place in the list.
- **Production queue.** Type a new number in the # box and press Enter to move a waiting order anywhere, or drag it. Orders in production keep the first places. The change log now says what moved ("PO-5003 from #8 to #2").
- **On the floor now** shows 4 orders for each stage, then "+17 more". Print sequence still prints every order.
- **Opening one order or shipment** from another page goes to the right page of the list.
- **Try it:** the "Try with 200+ rows" button at the bottom of the menu adds made-up rows. "Back to the small sample" removes them.

For the real system: search, sort and pages should run on the server, so only one page of rows is loaded at a time.

## Fixed
- Tables fit a 1366 px laptop, so the Status column on Payments and the buttons on Production and Dispatch are no longer cut off. On tablets and phones each row becomes a small card.
- Phones: the page now fits the screen, with a menu button and larger touch targets.
- Forms mark every wrong field at once, with a message under each, and jump to the first one.
- Closing a form with typed text asks "Close without saving?" first. Esc closes any popup and Tab stays inside it.
- A short message appears after saving. A new lead has "Open lead"; marking a lead as lost has "Undo".

## Easier to find
- One search box in the header for customer, contact, PO, invoice and LR number. Press / to jump to it.
- Leads: stage and salesperson filters, "Follow-up due", and sorting. Payments: totals, filters (Pending, Over 45 days, Paid) and a details popup for each invoice.
- Every page has its own link, so Back, Forward and refresh stay in the right place.

## Shorter pages
- Dispatch has tabs: Ready to pack, Packed, Dispatched, Overdue.
- Lead and project pages show the next step at the top, then tabs: Overview, Activity, Documents. Projects also have Shipments and payments, and Requirement. Leads with a BOQ also have Requirement.
- New lead asks for the basics first. The rest is under "More details", and industry and department now start as "Not set".

## Dashboard and names
- "To do today" lists late items, approvals, follow-ups and orders not in the queue, above the charts.
- Sales has its own dashboard, with only their leads and customers. Their notifications are limited the same way. Orders, Dispatch and Payments have an "Only my customers" filter for Sales.
- One name for each thing: Purchase orders, Projects, Star Safety Hub.
- Production stages now follow requirements v4: Fabric cutting, Logo printing, Production starts, Thread cutting, Individual / 25 piece packing. The stages in the sample orders were renamed to match.

# Sidebar by phase: 16 Dec 2026

From the requirements v4 (15 Dec 2026). `index.html` includes these changes.

## Changes
- Sidebar is now Dashboard, Leads to PO, PO to Invoice, Invoice to Payment and Employees (admin only). Each phase has its own colour: blue, purple and green.
- The earlier pages are tabs at the top of each phase. Leads to PO: Leads, Projects. PO to Invoice: Purchase orders, Production queue, Dispatch and tracking. Invoice to Payment opens Payments directly.
- The "Products and fabrics" page is no longer in the menu. Its product and fabric lists still fill the forms.
- Documents: new sidebar page with 14 folders: the 12 from the requirements (Lead requirement, Sample sheet, Company catalogue, Purchase order, Production chart, Invoice, Costing sheet, Sample, Forwarding, Cover, Packing, Others) plus Technical data sheet (TDS) and Quotation. A folder lists its documents newest first, with search, customer, linked PO, lead, type and date filters, and sorting by date or document number. The first page can search all folders. Documents saved on a lead, PO or shipment appear by themselves. Costing sheets are for the Admin only, and Sales sees lead documents only for their own leads.
- Sample data: three older sample sheets (0225 to 0227) and six company documents added.
- Dashboard: one chart per phase under the top cards. Leads by stage (bars), purchase orders by status (bars), and invoiced money split into received, pending, pending over 45 days and deducted (ring). Clicking a bar opens that list, filtered. The charts follow the sample data as it changes.
- The count on a phase is the total of the counts on its tabs.

# Orders, production queue, employees: 1 Dec 2026

`index.html` is still the old export. Download a new export from the preview canvas and replace it before merging.

## Changes
- Sidebar: "Clients" is now "Projects" (page title and subtitle too), and "Orders" is now "Purchase orders".
- Purchase orders: new "Delivered" filter showing only orders whose shipments are all delivered, with the delivery date and a green Delivered status. Clicking the PO opens its shipment in Dispatch and tracking. "All" now lists open and delivered orders.
- Production queue: the owner can drag waiting orders up or down to change the sequence. A "Save order" / "Cancel" bar appears when the sequence changes. Saving logs the change and adds "Moved from #x to #y" to each moved order's timeline. Orders already in production cannot be moved. Sales still use Request priority.
- New "Employees" tab under Setup (admin only): list of employees with designation, access (Admin, Sales, Production, Dispatch, Accounts), phone, email and invite status. Add and edit employees in a popup. "Send invite" / "Resend invite" shows the invite email before sending. In the prototype no real email is sent, and access is a label only.
- Dispatch and tracking: clicking any top card scrolls to "Step 3 · Dispatched shipments" and filters it (Ready to pack and Packed show all).

# Real documents: correction against the client's own formats, 29 Nov 2026

The client sent 12 real documents. The prototype fields were guesses from the meeting recording; they now follow these documents. The aim is to keep the system simple for an 8–10 person non-technical team: type once, and each document is filled in from the step before, so staff check it and print.

`index.html` is still the old export. Download a new export from the preview canvas and replace it before merging.

## How the documents link
Inquiry mail and BOQ Excel → lead → sample sheet (0228) → TDS (A-337) → quotation (3200, shows the sample no.) → customer PO → production sheet (job 1015) → invoice in Busy (SSH/26-27/2400) → packing list (same serial), forwarding note (NUG = cartons), parcel labels, envelope → payment (interest after 45 days, as printed on the invoice).

## Sales
- New lead: "Inquiry received by" (Mail, Phone, WhatsApp, Visit), inquiry date, attach the inquiry mail or BOQ Excel. "Fill products from the BOQ" reads the lines. Each product is marked Make or Buy-in.
- Lead page: an Inquiry card with what the customer asked us to include, and the site-wise BOQ table (12 sites in the example).
- Documents card: Create sample sheet, Create TDS, Create quotation. Each opens a form already filled from the lead (the TDS from the latest sample sheet; the quotation from the latest TDS and sample sheet), saves to the lead and opens a print page in the client's layout. Saved documents can be edited and printed again.
- One spec form with the labels from the client's sheets (FABRIC, TAPE, CLOSURE, BINDING, UPPER POCKET, LOWER POCKET, CHEST POCKET, CUFF, ADD-ONS, LOGO, BOTTOM, PANT POCKET, BACK POCKET, ACCESSORIES). Picking a style (Vest, Jacket, Trouser, Coverall, Other) shows only that style's fields. Each field is a text box with suggestions.
- Quotation terms default to the client's usual text. A BOQ inquiry also gets quantities, line totals, transport for all locations and a grand total.
- Each contact has "Print envelope".

## Orders and production
- Upload PO: item code, rate (order value is now worked out), size boxes S to 6XL instead of "M / L / XL" text, "Same spec as" a quotation line, sample sheet or TDS, LD Yes/No with terms, and the delivery date (DP).
- Split across delivery sites: one row per site with address, contact and quantity per item; the form checks the site quantities add up to the PO.
- The guessed colour, logo method, tape and closure selects are removed.
- PO page: "Production sheets", one per Make item with its own job number, printed like the client's sheet (job no. and date, LD, DP, customer, P.O., item code, spec, size quantities, total). A "Delivery sites" card shows each site and whether it has been sent.
- Production queue shows the job number with each item.

## Dispatch
- Packing and dispatch are two separate steps.
- Pack: pick the site (split orders), consignee address, envelope Kind Attention, a cartons table (weight, item, carton description, quantity) suggested from the sizes, packing-list shipment and additional notes, invoice no. and date from Busy, and an optional upload for any packing instructions or documents. "Mark as packed" saves it.
- Packed, waiting for dispatch: a list of every packed shipment with its cartons (item, description, quantity, weight), uploaded packing documents, and prints (Packing list, Parcel labels, Envelope). "Edit packing" corrects anything until it is dispatched.
- Dispatch: a separate button opens transporter, station, GR / LR no. and date, expected delivery, GR paid / To pay, CC attach, door delivery and a note for the transporter. "Dispatch now" marks it dispatched; after that there is no edit option, and the Forwarding note can be printed.
- Packing instructions are generic: no carton type or packing cover is enforced. The packing cover print is removed.
- A split order stays in Ready to pack until every site is packed, and stays open until every site is dispatched; each site gets its own invoice and payment row.

## Payments and setup
- Payments show the invoice date and grand total. The 45-day flag now refers to the invoice's own terms (interest @ 18% p.a. after 45 days).
- "Products and standards" is now "Products and fabrics": the product list, a fabric list (10 FR fabrics plus the hi-vis fabrics in the documents), and the company details used on every print.

## Sample data
- Rebased on the documents: ABC Limited (sample 0228, job 1015, two sites Bengaluru and Kannur), AGG Limited (TDS A-337, quotation 3200), a 12-location BOQ inquiry, and invoice SSH/26-27/2400. Invoice numbers use the SSH/26-27/ format.
- The prototype is hosted publicly, so the customer and people from the real inquiry mail and invoice are renamed (Pearl Retail Pvt Ltd, Arka Energy Pvt Ltd) and phone numbers and emails are made up. Bank details are not included.
- Shipments that pointed to POs that did not exist now have their closed orders.

## Still open
- The real production stages (still placeholders).
- "CC ATTACH" on the forwarding note is read as a copy of the invoice attached. To confirm with the client.
- Pictures (garment sketch, fabric photo) are placeholders; uploading pictures can come later.

# Feedback branch: Vikas review, 27 Nov 2026

Source of the prototype (Design canvas format). `index.html` on this branch is still the old export; download a new export from the preview canvas and replace it before merging.

## Changes
- Forms open as modal popups: new lead, mark as lost, log activity, add contact, upload document, view document, meeting-recording summary, upload PO, log reminder, request priority. Close with ×, Cancel, Esc or a click outside.
- New lead: company name, plant, industry, source; contact person name, designation, department, phone, email; several product lines, each with sizes, quantity, target price and customisation; salesperson assignment for admins. Required fields are checked.
- Activity log records who from the customer (contact chips or a typed name), what was discussed, date and time, who from our side, where (meetings), outcome, next step and next follow-up. The timeline shows all of these.
- Contacts show phone and email, with Call, WhatsApp, Email and "Log what happened" buttons, plus Add contact.
- Documents have View (preview popup) and Download buttons. In the prototype the download is a sample text file.
- Requirement card lists each product line separately with its standard.
- Notification bell in the header: follow-ups due, priority requests, late-penalty dates within 7 days, new customer reminders, overdue shipments and payments over 45 days, with unread count and Mark all as read.

## PO changes
- PO page redesigned: header with customer PO, plant and handler; progress line (PO received → In queue → In production → Ready to pack → Dispatched → Delivered → Paid); key dates with days left; payment terms; delivery address and invoice envelope; items with size-wise quantities and totals; production chart; customer reminders; PO history.
- Production button: "Go to Production queue · #3 of 5" while the order waits. Once it starts, a green "Added to production · being made now" status replaces it. When made items are done, it shows "Production done" and a "Go to Dispatch" button.
- Orders list: deliver-by with days left, item summary, clear status, reminders, and filters (All, Waiting, In production, Ready to dispatch) with counts.
- New order (upload PO): the AI-read fields and item lines are editable (customer PO number, dates, penalty, payment terms; item, sizes, quantity per size, Make or Buy-in; add or remove items), with checks before saving.
- Example PO-4477 (Indus Highways, repeat order) is saved but not yet in the production queue, waiting for logo artwork. Its PO page shows an "Add to production queue" button. It appears under a new "Not in queue" filter in Orders and in notifications. The new-order popup has a tick box to add the order to the queue now or later.

## Production queue changes
- Production stages: Added to queue → Cutting → Stitching → Logo printing / embroidery → Reflective tape → Quality check → Ready for packing. Every change is saved with date, time and who updated it.
- "On the floor now" board: count of orders and PO numbers at each stage, plus Not in queue, Waiting and Ready for packing.
- Queue table: when each PO joined the queue and how long it has waited, current stage with how long it has been there and a progress bar, deliver-by with days left. Actions: Start production (first order, admin), Move to next stage (admin), Request priority.
- Timeline per PO (button on each row): every stage with date, time, who updated it and how long it took. Priority moves appear in it too.
- The PO page history and the Orders list show the production stage.
- Open question: the real production stages are not confirmed yet. The stages above are placeholders.

## Dispatch and tracking changes
- Summary boxes: Ready to pack, Packed, In transit, Out for delivery, Overdue, Delivered. Clicking one filters the list.
- Shipments list: invoice and PO, customer and city, transporter and LR, dispatched date and time, expected date with days left or days late, last tracking update with time and source (transporter website or a named person), status.
- Shipment details: PO, envelope, box-wise packing, delivery address, printed labels, proof of delivery, and a tracking timeline (Packed → Dispatched → In transit hubs → Out for delivery → Delivered, plus follow-ups) with date, time and source.
- Log follow-up popup: how, who you spoke to, what they said, optional new expected date (keeps the first promised date).
- Update status popup for transporters without online tracking: In transit (with place), Out for delivery, or Delivered (received by, proof of delivery file).
- Pack and Dispatch each open as a popup. Packing records the Packed entry with time; Dispatch records the Dispatched entry later.

## Header and sidebar
- Header back to the earlier white style (orange mark, "Star Safety Hub", "Lead to Payment · prototype with sample data", black and white role buttons), keeping the notification bell.
- Sidebar grouped into Sales, Operations, Accounts and Setup, with an icon per item, a clearer active state, counts (follow-ups due, orders not in queue, requests to approve, overdue shipments, payments over 45 days) and a user card with Busy sync and office network status at the bottom.

## Step-by-step guidance (30 Nov)
- Shorter page descriptions on Production queue and Payments.
- Dispatch steps say which button to click; Step 3 has a one-line hint; the empty Packed list says what to do.
- Pack and Dispatch popups open with one line on what to fill and which button to click.

## Dispatched order details (30 Nov)
- Each dispatched shipment has a "View full details" button. It opens one popup with every document used for that order, grouped by stage: Order (customer PO), Production (production sheets), Packing (packing covers, uploaded packing documents, packing list, parcel labels), Dispatch (invoice, envelope, forwarding note, GR / LR) and Delivery (delivery confirmation, proof of delivery files). Printed documents open with one click; documents from before go-live are marked as having no copy. Below that: items and quantities, what was packed, and the delivery address and status. "Add proof of delivery" uploads a file to the order.
- A proof-of-delivery file added in "Update status" also shows in the popup.

## Sales can update production (30 Nov)
- With no separate operations person, the sales user can now start production and move orders through the stages, up to Ready for packing. Every change still records who made it. Approving priority changes stays with Admin.

## Finishing touches (30 Nov)
- Less text: page descriptions, form hints and step notes cut to one short line (about 40 texts). Sample data is unchanged.
- Dashboard: the three cards in the middle row are now the same height.
- Every page opens at the top when you switch pages from the menu.
