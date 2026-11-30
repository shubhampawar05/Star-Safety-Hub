-- =====================================================================
-- Star Safety Hub — starting data (run after schema.sql)
-- Values come from the client's real documents (29 Nov 2026) and PRD v2.
-- Items marked "to confirm" are working assumptions (PRD section 11).
-- No bank details, customers or people are seeded.
-- =====================================================================

BEGIN;
SET search_path = ssh, public;

-- System user for background runs and imports. It cannot log in (no valid hash).
-- The first real Admin is created by the installer with a chosen password.
INSERT INTO users (full_name, login, password_hash, is_admin, is_active)
VALUES ('System', 'system', '!', true, false);

-- Sizes (FR-SPEC-05, BR-11)
INSERT INTO sizes (code, alt_label, sort_order) VALUES
  ('S',NULL,1),('M',NULL,2),('L',NULL,3),('XL',NULL,4),('2XL','XXL',5),('3XL','XXXL',6),
  ('4XL',NULL,7),('5XL',NULL,8),('6XL',NULL,9),
  ('UK6',NULL,21),('UK7',NULL,22),('UK8',NULL,23),('UK9',NULL,24),('UK10',NULL,25),('UK11',NULL,26),
  ('ONE',NULL,100);

INSERT INTO size_sets (name) VALUES ('Garment S-6XL'), ('Shoe UK 6-11'), ('No size');
INSERT INTO size_set_sizes (size_set_id, size_code)
SELECT ss.id, s.code FROM size_sets ss JOIN sizes s ON s.code LIKE 'UK%' WHERE ss.name = 'Shoe UK 6-11';
INSERT INTO size_set_sizes (size_set_id, size_code)
SELECT ss.id, s.code FROM size_sets ss JOIN sizes s ON s.sort_order < 20 WHERE ss.name = 'Garment S-6XL';
INSERT INTO size_set_sizes (size_set_id, size_code)
SELECT id, 'ONE' FROM size_sets WHERE name = 'No size';

-- Units (one list; quotation prints Each/Pair)
INSERT INTO units (code, quotation_label, sort_order) VALUES
  ('Pcs','Each',1),('Pairs','Pair',2),('Nos','Each',3),('Sets','Set',4);

-- Styles and spec fields, labels as on the client's sheets (FR-SPEC-01)
INSERT INTO styles (code, name, size_chart_heading, sort_order) VALUES
  ('vest','Vest','SIZE CHART OF VEST',1),
  ('jacket','Jacket','SIZE CHART OF JACKET',2),
  ('trouser','Trouser','SIZE CHART OF TROUSER',3),
  ('coverall','Coverall','SIZE CHART OF COVERALL',4),
  ('long_coat','Long coat','SIZE CHART OF LONG COAT',5),
  ('other','Other','SIZE CHART',6);

-- Common fields on every style
INSERT INTO spec_fields (style_code, field_key, label, sort_order, is_header)
SELECT s.code, f.key, f.label, f.ord, f.hdr
  FROM styles s
 CROSS JOIN (VALUES
   ('fabric','FABRIC',10,true),
   ('tape','TAPE',20,true),
   ('closure','CLOSURE',30,false),
   ('binding','BINDING',40,false),
   ('logo','LOGO',80,false),
   ('add_ons','ADD-ONS',90,false),
   ('accessories','ACCESSORIES',95,false),
   ('other_notes','OTHER NOTES',99,false)) AS f(key, label, ord, hdr);

-- Style-specific fields (Coverall / Long coat: to confirm, Q-20)
INSERT INTO spec_fields (style_code, field_key, label, sort_order) VALUES
  ('vest','upper_pocket','UPPER POCKET',50),
  ('vest','lower_pocket','LOWER POCKET',55),
  ('vest','neck','NECK',60),
  ('jacket','chest_pocket','CHEST POCKET',50),
  ('jacket','cuff','CUFF',55),
  ('jacket','collar','COLLAR',60),
  ('jacket','bottom','BOTTOM',65),
  ('trouser','pant_pocket','PANT POCKET',50),
  ('trouser','back_pocket','BACK POCKET',55),
  ('coverall','chest_pocket','CHEST POCKET',50),
  ('coverall','cuff','CUFF',55),
  ('coverall','collar','COLLAR',60),
  ('coverall','pant_pocket','PANT POCKET',65),
  ('long_coat','chest_pocket','CHEST POCKET',50),
  ('long_coat','cuff','CUFF',55),
  ('long_coat','collar','COLLAR',60),
  ('long_coat','bottom','BOTTOM',65);

-- Suggestions seen on the real documents (FR-SPEC-02)
INSERT INTO spec_suggestions (field_key, value) VALUES
  ('fabric','Rehman Net - 130 GSM'),
  ('fabric','QUIPPO (Blue) - VARDHMAN 200'),
  ('fabric','100% Polyester Mesh Type 150 GSM'),
  ('fabric','100% Polyester Mesh Type 130 GSM'),
  ('tape','3M-2925 (2V+1H)'),
  ('tape','2.0" Wide, 3M-2925 Glass Bead Reflective Tape with 2V+2H Pattern'),
  ('tape','IL-WM'),
  ('closure','Velcro Closure'),
  ('closure','White Zipper Closure'),
  ('closure','6 Nos. Steel Buttons'),
  ('binding','Same'),
  ('binding','Same Colour Binding'),
  ('upper_pocket','ID Pocket with Binding'),
  ('lower_pocket','2 Nos. 3D Pocket with Flap & Velcro'),
  ('lower_pocket','2 Nos. Lower Pocket'),
  ('chest_pocket','2 Nos. Normal Pockets with Flap & Velcro'),
  ('cuff','Normal'),
  ('add_ons','Indian Collar, Hanger Loop'),
  ('add_ons','Belt Loop, Elastic Waist'),
  ('bottom','Belt Type'),
  ('pant_pocket','2 Nos. Cross Pocket'),
  ('back_pocket','2 Nos. Normal with Flap & Velcro'),
  ('accessories','Hanger Loop | 3M Hanging Tag'),
  ('other_notes','With Label');

-- Production stages: placeholders until the client confirms (Q-10)
INSERT INTO production_stages (name, sort_order, fixed_role) VALUES
  ('Waiting',0,'waiting'),
  ('Cutting',10,NULL),
  ('Stitching',20,NULL),
  ('Logo printing or embroidery',30,NULL),
  ('Reflective tape',40,NULL),
  ('Quality check',50,NULL),
  ('Ready for packing',100,'ready');

-- Lists (FR-MST-04)
INSERT INTO list_values (list_code, value, sort_order, is_system) VALUES
  ('lost_reason','Price too high',1,false),
  ('lost_reason','Quantity too small',2,false),
  ('lost_reason','Quality not approved',3,false),
  ('lost_reason','Went to a competitor',4,false),
  ('lost_reason','No response',5,false),
  ('lost_reason','Budget dropped',6,false),
  ('lost_reason','Other',99,true),
  ('hold_reason','Logo artwork awaited',1,false),
  ('hold_reason','Customer asked to wait',2,false),
  ('hold_reason','Payment issue',3,false),
  ('hold_reason','Sample approval awaited',4,false),
  ('hold_reason','Sizes to follow',5,false),
  ('hold_reason','Other',99,true),
  ('cancel_reason','Customer cancelled',1,false),
  ('cancel_reason','Duplicate entry',2,false),
  ('cancel_reason','Other',99,true),
  ('lead_source','Sales team',1,false),
  ('lead_source','Referral',2,false),
  ('lead_source','Existing customer',3,false),
  ('lead_source','Website',4,false),
  ('lead_source','Other',99,true),
  ('department','Purchase',1,false),
  ('department','Safety',2,false),
  ('department','Stores',3,false),
  ('department','Accounts',4,false),
  ('department','Other',99,true),
  ('industry','Oil and gas',1,false),
  ('industry','Energy and power',2,false),
  ('industry','Construction and infrastructure',3,false),
  ('industry','Manufacturing',4,false),
  ('industry','Retail and logistics',5,false),
  ('industry','Government',6,false),
  ('industry','Other',99,true),
  ('document_type','Inquiry or BOQ',1,true),
  ('document_type','TDS',2,false),
  ('document_type','Test report',3,false),
  ('document_type','Certificate',4,false),
  ('document_type','Artwork or logo',5,false),
  ('document_type','Sample photo',6,false),
  ('document_type','Customer email',7,false),
  ('document_type','PO',8,true),
  ('document_type','PO amendment',9,true),
  ('document_type','GR copy',10,true),
  ('document_type','Proof of delivery',11,true),
  ('document_type','Meeting recording',12,true),
  ('document_type','Packing document',13,true),
  ('document_type','Other',99,true);

-- Number series: continue from the latest real document (Q-18: confirm on go-live day)
INSERT INTO number_series (code, label, prefix, next_number, pad_width) VALUES
  ('sample_sheet','Sample sheet','',229,4),     -- last seen 0228
  ('tds','TDS','A-',338,0),                     -- last seen A-337
  ('quotation','Quotation','',3201,0),          -- last seen 3200
  ('job','Job sheet','',1016,0),                -- last seen 1015
  ('order','Order (internal)','SO-',1,4),
  ('lead','Lead (internal)','L-',1,4);

-- Settings (FR-MST-08)
INSERT INTO settings (key, value, description) VALUES
  ('going_cold_days','15','Days without activity before a lead is flagged Going cold'),
  ('target_buffer_days','3','Job target date = DP minus this many days'),
  ('pod_missing_days','7','Days after delivery before missing proof is flagged'),
  ('default_credit_days','45','Credit days for new orders'),
  ('not_in_queue_days','3','Days an order may stay out of the queue before a notification'),
  ('quote_validity_days','90','Default quotation validity'),
  ('quote_expiry_warning_days','7','Notify this many days before a quotation expires'),
  ('rate_contract_warning_days','30','Notify this many days before a rate contract ends'),
  ('dp_warning_days','7','Warn this many days before DP'),
  ('notification_hour','9','Hour of the day the date-based notifications are made'),
  ('size_label_style','{"job_sheet":"2XL","sample_sheet":"2XL","packing_list":"XXL","tds":"XXL"}','Size label per print (BR-11)'),
  ('busy_sync_mode','"excel"','excel until the Busy link is confirmed (Q-13); then api'),
  ('gst_rates','[0, 5, 18, 40]','GST rates offered on lines (to confirm with the accountant, Q-26)'),
  ('garment_gst_threshold','{"amount": 2500, "below": 5, "above": 18}','Warn when a garment price and its GST % do not match (to confirm, Q-26)'),
  ('heavy_carton_kg','60','Warn when a carton is heavier than this');

-- Company details as printed on the invoice and parcel label (no bank details)
INSERT INTO company_profile (legal_name, brand_name, address_line1, address_line2, city, state, pin,
  telephone, mobiles, email_primary, email_secondary, website_primary, website_secondary,
  tagline_primary, tagline_secondary, gstin, pan, msme_no, signatory_name, signatory_title, default_quote_terms)
VALUES ('STAR SAFETY HUB', 'INLIGHT', 'I-31/B, DLF Industrial Area, Phase 1', NULL, 'Faridabad', 'Haryana', '121003',
  '+91 129 4322566', '+91 9818085983, 9871568003', 'inlight@inlightsafety.com', 'inlight@reflectivesafetyjackets.in',
  'www.inlightsafety.com', 'www.reflectivesafetyjackets.in',
  'Manufacturer of ISI Certified Flame Retardant & Hi-Visibility Workwears',
  'Manufacturer of FR & Hi-Vis Protective Workwear',
  '06ABUFS9198L1ZW', 'ABUFS9198L', 'UDHYAM-HR-03-0001347', 'Naveen Gupta', 'Partner',
  '["Prices are F.O.R. Ex-Works, Faridabad","Freight charges extra as per actual or To-Pay Basis","Material delivery within 15 days.","GST extra (HSN as per item)","Payment terms as agreed","Price validity 90 days from the date of quotation."]');

-- Transporters seen on the documents. Tracking type set once the API check is done (Q-14).
INSERT INTO transporters (name, tracking_type, default_transit_days) VALUES
  ('TCI Freight','none',5),
  ('DTDC','none',5);

-- Fabrics: the 10 FR fabrics from the packing cover file, and hi-vis fabrics from the documents
INSERT INTO fabrics (name, kind, fibre_blend, gsm, gsm_tolerance, weave, standards, garment_types) VALUES
 ('ARCLIGHT AS-150','fr','49% M-Aramid + 49% FR Viscose + 2% Anti Static',150,'+ 5%','Plain',
  '[{"property":"Flame Resistance","standard":"EN ISO 11612:2015 (A1, A2, B1, C1 & F1)"},{"property":"Electric Arc","standard":"ASTM F 1959 (ATPV 5.8 Cal/cm2) CAT-1"}]','{}'),
 ('ARCLIGHT AS-180','fr','Aramid + FR Viscose + Multiblend',180,'+ 5%','Twill',
  '[{"property":"Flame Resistance","standard":"EN ISO 11612:2015 (A1, A2, B1, C1 & F1)"},{"property":"Electric Arc","standard":"ASTM F 1959 (ATPV >8.0 Cal/cm2), CAT-2"},{"property":"Antistatic","standard":"EN 1149-5:2018"}]','{}'),
 ('INLIGHT IFR-180','fr','Modacrylic + Multiblend',180,'+ 5%','Twill',
  '[{"property":"Flame Resistance","standard":"EN ISO 11612:2015 (A1, A2, B1, & C1)"}]','{}'),
 ('ARCLIGHT AS-240','fr','Modacrylic + Multiblend',240,'+ 5%','Ripstop',
  '[{"property":"Flame Resistance","standard":"EN ISO 11612:2015 (A1, A2, B1, C1, E1 & F1)"},{"property":"Electric Arc","standard":"ASTM F 1959 (ATPV - 8.6 Cal/cm2), CAT-2"},{"property":"Antistatic","standard":"EN 1149-5:2018"}]','{}'),
 ('FLAME AI-380','fr','70% FR Viscose + 30% Nylon',380,'+ 5%','Satin 4/1',
  '[{"property":"Flame Resistance","standard":"EN ISO 11612:2015 (A1, A2, B1, C1, D3, E3 & F1)"}]','{Coverall,Jacket,Trouser}'),
 ('FLAMELIGHT IFR-150','fr','93% Meta Aramid + 5% Para Aramid + 2% Anti Static',150,'+ 5%','Plain',
  '[{"property":"Flame Resistance","standard":"EN ISO 11612:2015 (A1, A2, B1, C1, & F1)"},{"property":"Antistatic","standard":"EN 1149:2008"}]','{"Long Coat",Jacket,Trouser}'),
 ('FLAMELIGHT IFR-200','fr','93% Meta Aramid + 5% Para Aramid + 2% Anti Static',200,'+ 5%','Twill',
  '[{"property":"Flame Resistance","standard":"EN ISO 11611 Class-2; EN ISO 11612:2015 (A1, A2, B1, C1, & F1)"},{"property":"Functional Finish","standard":"Oil & Water Repellent"}]','{Coverall,Jacket,Trouser}'),
 ('FLAMELIGHT-380','fr','100% Cotton',380,'+ 5%','Satin 4/1',
  '[{"property":"Flame Resistance","standard":"EN ISO 11612:2015 (A1, A2, B1, C1, E3 & F2)"},{"property":"Electric Arc Flash","standard":"EN IEC 61482-1-1 (ATPV 18 cal/cm2)"},{"property":"Welding Resistance","standard":"EN 11611:2007 (Class II)"}]','{Coverall,Jacket,Trouser}'),
 ('FLAMELIGHT-240','fr','100% Cotton',240,'+ 5%','Twill',
  '[{"property":"Flame Resistance","standard":"EN ISO 11612:2015 (A1, A2, B1, C1 & F1)"},{"property":"Welding Resistance","standard":"EN ISO 11611:2015 (Class 1)"}]','{Coverall,Jacket,Trouser}'),
 ('DENIM IFR-375','fr','Denim + Modacrylic + Multiblend',375,'+ 5%','Twill',
  '[{"property":"Flame Resistance","standard":"EN ISO 11612:2015 (A1, A2, B1, C1, E3 & F1)"},{"property":"Antistatic","standard":"EN 1149-5:2008"},{"property":"Functional Finish","standard":"Oil and Water Repellant"}]','{}'),
 ('POLYLIGHT Air','hivis','100% Polyester Fabric',130,NULL,'Knitted Mesh','[]','{Vest}'),
 ('Rehman Net','hivis',NULL,130,NULL,'Net','[]','{Vest}'),
 ('Polyester Mesh 150','hivis','100% Polyester',150,NULL,'Mesh','[]','{Vest}'),
 ('QUIPPO (Blue) - VARDHMAN','hivis',NULL,200,NULL,NULL,'[]','{Jacket,Trouser}');

-- Same accessories checklist on every FR fabric in the packing cover file
UPDATE fabrics SET accessories =
  '["IFR Thread (Make: COATS)","FR Velcro","IFR Zipper (Make: YKK)","FR Elastic","IFR Reflective Tape"]'
 WHERE kind = 'fr';

UPDATE fabrics SET wash_care = ARRAY['Machine/Hand Wash','No Chlorine Bleach','Dry Clean Not Possible','Tumble Dry Low','Iron Low Setting'];

-- Products. HSN/GST only where a real document shows it (Q-26); the rest need setup.
INSERT INTO products (name, style_code, category, default_supply, hsn, gst_rate, unit_code, size_set_id, needs_setup)
SELECT p.name, p.style, p.cat, p.supply, p.hsn, p.gst, p.unit,
       (SELECT id FROM size_sets WHERE name = p.sizeset), p.setup
  FROM (VALUES
    ('Reflective Safety Vest','vest','hivis','make','62104090',5.00,'Pcs','Garment S-6XL',false),   -- quotation 3200
    ('Reflective Jacket','jacket','hivis','make','39269099',18.00,'Pcs','Garment S-6XL',false),    -- invoice SSH/26-27/2400
    ('FR Coverall','coverall','fr','make',NULL,NULL,'Pcs','Garment S-6XL',true),
    ('FR Jacket','jacket','fr','make',NULL,NULL,'Pcs','Garment S-6XL',true),
    ('FR Trouser','trouser','fr','make',NULL,NULL,'Pcs','Garment S-6XL',true),
    ('FR Long Coat','long_coat','fr','make',NULL,NULL,'Pcs','Garment S-6XL',true),
    ('Safety Helmet',NULL,'bought_in','buy_in',NULL,NULL,'Nos','No size',true),
    ('Hand Gloves',NULL,'bought_in','buy_in',NULL,NULL,'Pairs','No size',true),
    ('Safety Shoes',NULL,'bought_in','buy_in',NULL,NULL,'Pairs','Shoe UK 6-11',true),
    ('3M Reflective Tape',NULL,'bought_in','buy_in',NULL,NULL,'Nos','No size',true)
  ) AS p(name, style, cat, supply, hsn, gst, unit, sizeset, setup);

-- Vest size chart from TDS A-337
INSERT INTO size_charts (name, style_code, columns, rows, tolerance_note) VALUES
 ('Vest standard (TDS A-337)', 'vest',
  '[{"key":"A","label":"Vest Exterior Chest Circumference"},{"key":"C","label":"Length"}]',
  '[{"size":"S","A":"41.0","C":"25.0"},{"size":"M","A":"43.0","C":"25.0"},{"size":"L","A":"45.0","C":"26.0"},{"size":"XL","A":"47.0","C":"27.0"},{"size":"2XL","A":"49.0","C":"27.0"},{"size":"3XL","A":"51.0","C":"28.0"}]',
  'All sizes are measured in inches. Measurements may have a tolerance of 0.5" to 1.0".');
UPDATE products SET size_chart_id = (SELECT id FROM size_charts WHERE name = 'Vest standard (TDS A-337)')
 WHERE name = 'Reflective Safety Vest';

COMMIT;
