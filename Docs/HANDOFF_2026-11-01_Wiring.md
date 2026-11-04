# Wiring handoff, prepared 2026-10-31 for 2026-11-01

Goal: one daily run **1 Prepare -> 2 Invoice -> 3 Payment -> 4 Clear -> 7 Reconciliation** per
statement file. **5 JV** and **6 Apply** stay separate runs. Architecture: `Docs/ARCHITECTURE_7_DIVISIONS.md`.

## Where things stand (end of 2026-10-31)

| # | Division | Entry today | Callable with arguments? | Tested |
|---|---|---|---|---|
| 1 | Prepare Data | block "If MAKE" in `Main.xaml` (lines ~386-550) -> `1_Prepare_Data/Bank_Statement.xaml` + `Advice_pdf.xaml` | parts only (Bank_Statement, Advice_pdf) | Dhaka Bank; SCB/CITI/HSBC built, not retested |
| 2 | Invoice | block "If INVOICE" in `Main.xaml` (lines ~551-3874) | no, inline in Main | SCB data, older runs |
| 3 | Payment | block "If PAYMENT" in `Main.xaml` (lines ~3875-4487) | no, inline in Main | older runs |
| 4 | Clear | block "If CLEAR" in `Main.xaml` (lines ~4488-5050) | no, inline in Main | older runs |
| 5 | JV | `5_JV/Oracle_JV_From_GL.xaml` (args) | yes | GL read ok; full live JV not run |
| 6 | Apply | `6_Apply/Oracle_Apply_Main.xaml` (no args) | Main only | GFL stages live |
| 7 | Reconciliation | `7_Reconciliation/Recon_Process.xaml` (args) / `Recon_Main.xaml` | **yes** | **live EBSDB 58/58** |

Isolation check: no division invokes another division's workflow (only `Common/`). Verified 2026-10-31.

### How Main.xaml runs today
- `For Each File in Folder` over `statements\*.xlsx` (line 350); each stage works on `CurrentFile`.
- Stage chosen by `mail_body.Contains("MAKE"/"INVOICE"/"PAYMENT"/"CLEAR")`; `mail_body` default = `"MAKE"`,
  so **only Prepare runs** by default. The `Mail_Trigger` invoke is commented out (line ~314).
- Commented out too: "Sequence Report Mail" (`mail_report_send`, line ~5056) and
  `Move File` to `C:\Users\Emon\Desktop\Accounts Payable\Output\` (line ~5088).
- Oracle login variables in Main: `user_name` / `user_password` (hardcoded defaults).

## Data contract between stages (the prepared workbook)
One workbook per statement, sheets **CASH / TT / GRN**, same header (GRN has extra GRN columns):
`BATCH_NAME, TO_ACCOUNT, CURRENCY, AMOUNT, TYPE, LC_NUMBER, BANK_DC_NO, EXPENSE_TYPE, INVOICE_DATE,
SUPPLIER_SITE_NAME, TRADING_PARTNER, COUNTRY_ORIGIN, DESCRIPTION, INVOICE_NO, Report, ACCOUNT,
Invoice_Status, Payment_Number, Clear_Transaction, Payment_Voucher_Number` (+ `Recon_Status, Recon_GL_Ref`).

| Stage | Reads rows where | Writes |
|---|---|---|
| 1 Prepare | statement file | the whole sheet; `Report` = Success / reason |
| 2 Invoice | `Report` = Success (clean) | `Invoice_Status` (Validated / Unpaid ...) |
| 3 Payment | invoice created | `Payment_Number`, `Payment_Voucher_Number` |
| 4 Clear | valid `Payment_Number` | `Clear_Transaction` = Success |
| 7 Recon | `Clear_Transaction` = Success | `Recon_Status`, `Recon_GL_Ref`, sheet `Recon_Requests` |
Sample of a finished file: `statements/Sampleofcomplete.xlsx` (backups in `../AccountsPayableProd_Backup/Backup/`).

## Plan for the wiring (proposal, same pattern as Reconciliation)
1. **Commit first** (folder move + recon are still uncommitted), Studio closed while files change.
2. Cut each Main.xaml block into a callable `<Division>_Process.xaml` in its folder
   (`1_Prepare_Data/Prepare_Process`, `2_Invoice/Invoice_Process`, `3_Payment/Payment_Process`,
   `4_Clear/Clear_Process`): In `File_Path` (+ settings), Out counts + `Summary`. Move the block's
   variables with it; Oracle login/user stays a shared input.
3. New daily runner (proposal: replace root `Main.xaml`, keep the old one as backup):
   ```
   For Each statement in statements\*.xlsx
     Try Prepare_Process   -> Catch: log, mark file failed, next file
     Try Invoice_Process   -> Catch: log, skip Payment/Clear for this file
     Try Payment_Process
     Try Clear_Process
     Try Recon_Process(Input_File = file)
     report mail (mail_report_send) + Move File to Output
   ```
   Each stage only takes rows the previous stage finished, so any stage can be re-run alone.
4. Add `Recon_Summary` (from Recon_Process) to the report mail body.
5. Test order: one statement file, test server first (SOP), then live.

## Ready / fixed today for the wiring
- Window selectors: these workflows were tied to the test window "Oracle Applications - SOP" and are
  now `title='Oracle Applications*'` (works on SOP and live EBSDB), validated:
  `Common/Oracle_GL_Download`, `1_Prepare_Data/Oracle_PO_Asset`, `2_Invoice/JavaEntry` (1 selector),
  `5_JV/Oracle_JV`, `6_Apply/Oracle_Apply_1_Request`, `_2_Check`, `_3_Download`. NOT yet run live after
  this change. All other Oracle workflows already used `Oracle Applications*`.
- Recon_Process is ready to be invoked: only `Input_File` is required.

## Watch out (learned today)
- The workbook must be **closed in Excel** during a run (Recon throws a clear error; the other
  stages may not).
- With Studio open, `uip rpa run` can compile a stale in-memory copy after files are changed on disk
  (BC30002 'Dictionary' not defined). Reopen the file in Studio or rerun.
- InvokeCode VB: write `System.Net.WebUtility`, `System.Text...`, `System.IO...` in full.
- `uip rpa run --input-arguments` must be repeated once per argument.
- Live Oracle (EBSDB) request IDs are 8 digits (81377044), test server 9 digits (108841623).

## Questions to settle tomorrow
1. Trigger: keep the mail keyword (MAKE/INVOICE/PAYMENT/CLEAR) or a daily schedule that runs all stages?
2. Report mail: recipients, and should it include the reconciliation summary/problem rows?
3. Output: keep moving finished files to `Desktop\Accounts Payable\Output\`?
4. Credentials: `user_name`/`user_password` are hardcoded in Main; move to an Orchestrator asset?
5. Which bank/unit to use for the first end-to-end test run?
