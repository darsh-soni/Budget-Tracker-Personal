# Bank alert emails → Pocket Ledger

`Code.gs` is a Google Apps Script that runs in **your own Google account** every 5 minutes. It reads bank alert
emails in Gmail and sends each purchase to your Pocket Ledger `wallet` endpoint with `"source": "email"`.

Use it for cards whose Apple Pay taps don't trigger the Shortcuts **Transaction** automation (often Interac
debit cards in Canada), and for purchases made without Apple Pay at all.

## What it reads

| Email | What gets logged |
|---|---|
| RBC **"Withdrawal Warning"** (`alerts.rbc.com`) | Amount and time on your RBC debit card. RBC doesn't include the store name, so it arrives as **"RBC Debit purchase"**: rename it in the app. |
| ↳ matches an Interac e-Transfer you sent to someone else | Logged as **"e-Transfer to NAME"** |
| ↳ matches an e-Transfer to/from yourself | **Skipped** (moving money between your accounts isn't spending) |
| ↳ matches a credit-card "payment received" email | **Skipped** (paying a card bill would double-count purchases already on the card) |
| Card purchase alerts (Amex, TD, Scotiabank, CIBC, BMO, Wealthsimple, Neo, KOHO, Tangerine, PC Financial) that state an **amount and a merchant** | Logged with that merchant |

The `wallet` function skips an email purchase when the same amount on the same card was already logged from
Apple Pay or by hand within 2 days, and an Apple Pay tap that arrives after its email replaces the generic name
with the real merchant.

## Setup (about 5 minutes, on a computer)

1. In Supabase, run `supabase/migrations/0002_email_source.sql` in the **SQL Editor** (allows the `email` source),
   and redeploy the `wallet` function with the latest `supabase/functions/wallet/index.ts`.
2. Go to **script.google.com** → **New project**. Name it "Pocket Ledger".
3. Delete the sample code and paste the contents of `Code.gs`. Save.
4. **Project Settings** (gear icon) → **Script Properties** → add:

   | Property | Value |
   |---|---|
   | `LEDGER_API_KEY` | Your key (Ledger → Settings → Apple Wallet → Copy Key) |
   | `SELF_NAMES` | Your own names as they appear on e-Transfer emails, comma-separated |
   | `RBC_CARD_NAME` | The RBC debit card's name in Ledger (default `RBC Debit`) |

5. Back in the editor, choose **setup** in the function menu and press **Run**. Approve the Gmail and
   "external request" permissions (Google shows an "unverified app" screen for personal scripts:
   **Advanced → Go to Pocket Ledger**).
6. Check **Executions** (left sidebar) after a few minutes. Each run logs how many purchases were logged,
   skipped or waiting.

To run it immediately, choose **syncNow** and press **Run**. To stop it, delete the trigger under **Triggers**.

## Tips

- Add a card in Ledger named exactly like `RBC_CARD_NAME` so RBC purchases land on it.
- Turn on purchase alerts in your Amex / other card apps (email channel) to cover non-Apple-Pay purchases on those cards.
- Withdrawals wait 15 minutes before being logged, so a matching e-Transfer email has time to arrive.
