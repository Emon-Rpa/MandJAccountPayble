# Accounts Payable: 7-division architecture (2026-10-31)

Source: PDD "Account Payable.pdf" (sections 1-30) + current project files.
Goal: split the project into 7 isolated divisions. Each division has its own
Main, can run alone, and talks to the others only through files (never by
invoking another division's workflows).

```
             +--> 2 Invoice --> 3 Payment --> 4 Clear --> 7 Reconciliation
1 Prepare ---|        (rows with      (rows with      (rows with      (checks Clear
  Data       |         Invoice OK)     Payment OK)     Clear OK)        really hit GL)
             |
5 JV        (isolated: GL download of dummy account -> journal for EUR gain/loss)
6 Apply     (isolated: prepayment report -> GRN -> invoice + apply prepayment)
```

## Handoff contract (the "work file")

Division 1 writes one prepared workbook per statement (today:
`Desktop\Accounts Payable\Output\<statement>.xlsx`, sheets CASH / TT / GRN).
Divisions 2, 3, 4, 7 read that same workbook and each owns its own status columns.
A division only picks rows where the previous division's status is success and
its own status is empty, so any division can be re-run safely.

| Division | Picks rows where | Writes columns |
|---|---|---|
| 2 Invoice | `Report` empty (clean data) and `Invoice_Status` empty | `Invoice_Number`, `Invoice_Status` |
| 3 Payment | `Invoice_Status` = success and `Payment_Number` empty | `Payment_Number`, `Payment_Status` |
| 4 Clear | `Payment_Number` valid and `Clear_Transaction` empty | `Clear_Transaction` (status), `Clear_Date` |
| 7 Reconciliation | `Clear_Transaction` = success and `Recon_Status` empty | `Recon_Status`, `Recon_GL_Ref` |

`Invoice_Status`, `Payment_Number`, `Clear_Transaction` already exist in Main.xaml.
`Payment_Status`, `Clear_Date`, `Recon_*` are new (to confirm).

## Division -> files

Shared (Common): `login.xaml`, `Oracle_Login.xaml`, `OpenJava.xaml`, `Navigator.xaml`,
`WARNINGBOX.xaml`, `ok_pop_up.xaml`, `BatchControl.xaml`, `unit.xaml`,
`mail_report_send.xaml`, `text_report.xaml`, `Mail_Trigger.xaml`.

### 1 Prepare Data (PDD 1-4, 9-12 data side, 13-14)
Bank statement -> standard format -> advice mail -> advice PDF -> enriched rows.
- `Detect_Bank.xaml`, `Bank_Statement.xaml`, `SCB_statement.xaml`, `DhakaBank.xaml`
- `Advice_pdf.xaml`, `outlook_mailbox.xaml`
- `DB_advice_reader.xaml`, `CITI_advice_reader.xaml`, `HSBC_advice_reader.xaml`
- `EUR_Action.xaml`, `BBLCANDCMLC.xaml`, `CmLC.xaml`, `ReadExcel(entryData)AndLogin_Navigation.xaml`
- `Oracle/PO_Asset/Oracle_PO_Asset.xaml` (machinery: asset date by LC)
- Rules: `Excel/Cash_Management_Entry.xlsx` (SCB_Rules, Bank_Config, EUR_Patterns, CITI, DB...), `Excel/Bank_Maps.xlsx`
- Status: Dhaka tested; SCB/CITI/HSBC built, untested after rework. Open decisions:
  DBL Sight Payment / Transfer USD-BDT / Prepayment apply, CITI NEEDS DECISION, TBD rules.
  Machinery processing (PDD 12) not built.

### 2 Invoice (PDD 15-16, 17-23, 24)
Foreign prepayment (22), local standard (23), GRN matching (24).
- `OpenJava_Invoice.xaml`, `INVOICE_NUMBER_QUERY.xaml`, `GRN_NUMBER_QUERY.xaml`
- `Foregn_Local.xaml`, `JavaEntry.xaml`, `2Lines.xaml`, `unwanted_match_screen.xaml`
- `GRNMatching.xaml`, `Action_PrePayment.xaml`, `SearchLC&Create.xaml`
- Status: in Main.xaml "If INVOICE" (CASH / TT / GRN sheets). Works on SCB data; new banks not run.

### 3 Payment (PDD 8, 25-26)
- `Go_To_Payment.xaml`, `Payments.xaml`, `Enter_Adjust_Invoice.xaml`
- Status: in Main.xaml "If PAYMENT". Writes `Payment_Number`.

### 4 Clear
- `Clear_Transaction.xaml` (Bank tab > Clear > Account/Transaction > Find > tick > value date / GL)
- Status: in Main.xaml "If CLEAR". Writes `Clear_Transaction`.

### 5 JV (PDD 28-30), isolated
GL download of dummy account 15604010010 -> read last balance DR/CR -> journal
DR/CR Exchange Gain/Loss 35107010001 vs Dummy 15604010010.
- `Oracle/GL_Download/Oracle_GL_Download.xaml` (verified live)
- `Oracle/JV/Oracle_JV_From_GL.xaml`, `Oracle/JV/Oracle_JV.xaml`
- Status: full live run pending; Conversion Date step must be re-added; per-unit loop missing.
- `GL_CHECK/GL_DOWNLOAD.xaml` = old duplicate, retire.

### 6 Apply (PDD 27), isolated
Prepayment report -> LC -> GRN -> new invoice (prepayment no + "M") -> match -> apply prepayment.
- `Oracle/Apply/*` (Oracle_Apply_Main = entry), data in `Apply_File/`
- Status: verified live on GFL per stage. Untested: successful match + apply in one run,
  duplicate invoice suffix. Other units (CAL, CGL, CWPL, GWN) not run.

### 7 Reconciliation (verified on live EBSDB 2026-10-31: 58/58 cleared rows found, 5 min)
Two files:
- `7_Reconciliation/Recon_Process.xaml`: callable. In: Input_File, Config_File, Save_Folder
  (GL_File\Recon), Report_Name, Sheet_Names (CASH,TT,GRN), Account_Column (ACCOUNT),
  Max_Wait_Minutes (30), Extra_Days (0), Write_Back (True). Out: Found, Differ, Missing, Skipped
  (Int32), Result_Table (DataTable: Sheet, Excel_Row, Unit, INVOICE_NO, LC_NUMBER, ACCOUNT, AMOUNT,
  INVOICE_DATE, DESCRIPTION, Recon_Status, Recon_GL_Ref, one row per cleared row), Summary (String).
- `7_Reconciliation/Recon_Main.xaml`: no args (finished-Main style), same settings as variables,
  invokes Recon_Process, logs Summary + problem rows.
Works on any `Oracle Applications*` window (SOP or EBSDB). Oracle must be logged in on a
responsibility that can submit "General Ledger - M&J Report" (View > Requests). The input
workbook must be closed in Excel (otherwise: "No data sheet ... could be read ... open in Excel?").
Rerun-safe: rows already "Found" are skipped; if nothing is left, no GL request is made.
EXPENSE_TYPE = Payment rows without ACCOUNT -> "Not checked: payment only (no invoice ACCOUNT)".
Company codes in Recon_Config Units: GFL 15, CGL 10, CWPL 40, CAL 20, GWN 50.
1. Read sheets CASH/TT/GRN of the processed workbook; take rows with
   `Clear_Transaction` = Success and `Recon_Status` <> Found.
2. Group by company (BATCH_NAME -> `Excel/Recon_Config.xlsx` sheet Units) + natural account
   (the invoice's `ACCOUNT` column, NOT the bank TO_ACCOUNT; rows without an 11-digit account ->
   "No valid ACCOUNT"); date range = min..max INVOICE_DATE (+Extra_Days).
   An account Oracle rejects (LOV opens) -> `Common/Oracle_Cancel_Submit_Request.xaml` closes the forms.
3. Submit every request first: `Common/Oracle_GL_Request.xaml` (returns Request_ID).
4. Then per request: `Common/Oracle_Request_Download.xaml` (find by ID, refresh until
   Completed, fail on Error status, View Output, save GL_<Unit>_<Account>_<ReqID>.xls).
5. Match each row in its GL file, 2 passes, each GL line used once: (1) Journal Line
   Description = sheet DESCRIPTION and same transaction amount; (2) LC_NUMBER in the
   description and same amount. Payment_Voucher_Number is NOT in the expense GL (it collides
   with other invoices' Sub ledger Ref) - not used.
   Recon_Status = Found | Found (by LC + amount) | Found, amount differs (...) | Not in GL |
   GL not downloaded: ... | No company code ... | No valid ACCOUNT; Recon_GL_Ref = voucher / doc / date.
6. Write sheets back + a `Recon_Requests` sheet (request list with ID, phase, status, file, error).
Offline test (VB logic compiled with dotnet on the sample sheet + fake GL): 87 cleared rows ->
3 requests; exact match Found, amount mismatch flagged, others Not in GL.
`Common/Oracle_Request_Download.xaml` is a general copy of Apply's 3_Download (file name input).
`GL_CHECK/GL_DOWNLOAD.xaml` (single request, no ID/status) is superseded.

## Cleanup candidates (not part of any division)
`test.xaml`, `Main(Autosaved)`, `SCB_statement(Autosaved)`, `SelectAction(Autosaved)`,
`SelectAction.uiform`, `Form/BankListForm.uiform` (check use), `hs_err_pid9736.log`,
`replay_pid9736.log`, `Screenshot*.png`, `GL_CHECK/`.

## Folder layout (files moved 2026-10-31, restore point = commit 70c3653 "Before Wiring")
```
Common/            login, Oracle_Login, OpenJava, Navigator, WARNINGBOX, ok_pop_up,
                   BatchControl, unit, mail_report_send, text_report, Mail_Trigger,
                   GRN_NUMBER_QUERY (Invoice + Apply), Oracle_GL_Download (JV + Recon)
1_Prepare_Data/    statement + advice workflows, EUR/BBLC/CmLC, Oracle_PO_Asset
2_Invoice/         entry/match workflows
3_Payment/         Go_To_Payment, Payments, Enter_Adjust_Invoice
4_Clear/           Clear_Transaction
5_JV/              Oracle_JV, Oracle_JV_From_GL
6_Apply/           Oracle_Apply_* (entry: Oracle_Apply_Main.xaml)
7_Reconciliation/  empty, to build
Main.xaml          still the old all-in-one Main (paths updated); to become the daily
                   runner 1 -> 2 -> 3 -> 4 -> 7
```
The old `Oracle/` folder is gone. Run examples in older handoffs that use
`Oracle/Apply/...`, `Oracle/JV/...` or `Oracle/GL_Download/...` now point to
`6_Apply/`, `5_JV/`, `Common/`.

Build note: `uip rpa build` fails on analyzer rules UI-DBP-006 (186), UI-REL-001 (122),
ST-DBP-003 (6). The counts are identical before and after the move, so the move did not cause them.
They are old workflow-analyzer findings, not compile errors.

Decisions: one daily run 1 -> 2 -> 3 -> 4 -> 7; JV and Apply run on their own.
