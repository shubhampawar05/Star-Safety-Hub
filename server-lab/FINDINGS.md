# Office network findings (our own office, test run)

These are from **our office**, where we tested on 9 Dec 2026. The client's office needs the same checks before installation.

Fill this in as you go through [LAB.md](LAB.md). **Confirmed** = you saw it yourself (write how). **Assumed** = not checked yet.

Don't put router passwords or `.env` secrets in this file.

| # | Question | Answer | Confirmed / Assumed | How I know / date |
|---|---|---|---|---|
| 1 | Mac private IP | 192.168.1.10 | Confirmed | `ipconfig getifaddr en0` |
| 2 | Gateway (router) IP | 192.168.1.1 | Confirmed | `route -n get default` |
| 3 | Office subnet | 192.168.1.x | Assumed (from 1 and 2) | |
| 4 | Public IPv4 (outbound) | 122.183.40.168 | Confirmed (outbound only) | 1.1 `curl -4 https://api.ipify.org`, 9 Dec 2026 |
| 5 | Hop 2 in traceroute | 10.240.168.137 (private), hop 3 172.28.1.202/.203 (private), hop 4 125.19.190.x (first public) | Confirmed | 1.2 `traceroute -n -m 4 1.1.1.1`, 9 Dec 2026 |
| 6 | Router WAN IP | | | 1.3, router status page, with owner's OK |
| 7 | WAN IP = public IP? | | | compare 4 and 6 |
| 8 | CGNAT or double NAT? | Unknown: private hops after the router fit both CGNAT and a normal ISP network. Router WAN IP decides. | Assumed | 5 and 6 |
| 9 | Public IP static or dynamic? | | | 1.4, re-check over days; ISP bill/support |
| 10 | IPv6 available? | | | 1.5 |
| 11 | Router brand / model | Airtel-supplied router (model unknown). Admin page at https://192.168.1.1/web_whw/#/login | Confirmed (brand), model pending | login page seen, 9 Dec 2026 |
| 12 | ISP name and plan speed | Airtel (speed unknown) | Assumed (from router branding) | confirm on bill / Airtel app |
| 13 | Phone on same LAN as Mac? | | | 1.6, phone Wi-Fi details |
| 14 | Guest Wi-Fi separate from main? | Office has **two Wi-Fi networks**. Phone on Wi-Fi A (same as Mac) reaches the app; on Wi-Fi B it gets ERR_ADDRESS_UNREACHABLE. Names of A/B and B's subnet: pending | Confirmed (two networks, B can't reach A) | phone test, 9 Dec 2026 |
| 15 | Devices can reach each other on Wi-Fi? | Yes: Android phone opened http://192.168.1.10:8080, signed in, saved a note | Confirmed | 4.3, 9 Dec 2026 10:28 UTC (nginx log) |
| 16 | Free Ethernet port on router/switch for the server? | | | look at the router |
| 17 | Who has the router admin password? | | | owner / vendor |
| 18 | Power cuts common? UPS available? | | | owner |
| 19 | Remote access (VPN) wanted by the client? | No (LAN-only, 8 Dec 2026) | Confirmed | client decision |

## What this means (fill in at the end)

- Hosting mode we're going with:
- What the vendor needs to do on the network:
- Open questions for the ISP:
