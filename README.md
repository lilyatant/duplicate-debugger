# Find duplicate causes

Finding duplicates in a table is easy. Finding **which column creates them** usually means comparing rows by eye. This project does the comparison for you, and can post the result in Slack every week.

![Example of the Slack message](images/slack_message.png)

*All names and numbers in this README and in the image are made up.*

## Example

Member 101 appears twice in `members`:

| member_id | status | city | updated_at |
|---|---|---|---|
| 101 | active | Paris | 2026-01-01 |
| 101 | cancelled | Paris | 2026-01-15 |

The result tells you why:

| value | nb_rows | caused_by | differences |
|---|---|---|---|
| 101 | 2 | status, updated_at | status: active \| cancelled<br>updated_at: 2026-01-01 \| 2026-01-15 |

## How it works

1. Keep only the rows whose key appears more than once.
2. Turn each column into a line: key, column name, value.
3. For each key, keep the columns that have more than one distinct value. Those are the causes.
4. Group them into one line per duplicated key.

You never have to list the columns yourself. Rows that are identical everywhere are reported as `fully identical rows`.

## What's in the repo

| File | Use it for |
|---|---|
| `dbt/duplicate_causes.sql` | dbt macro for **Snowflake** |
| `dbt/example_data_quality_tests.sql` | Example model that runs several checks |
| `bigquery/find_duplicate_causes.sql` | Stored procedure for **BigQuery** |
| `apps_script/data_police.gs` | Google Apps Script that posts the summary in **Slack** |

The Snowflake and BigQuery versions are independent: pick the one you need.

## Snowflake and dbt

1. Copy `duplicate_causes.sql` into the `macros/` folder of your dbt project.
2. Call it in a model:

```sql
{{ duplicate_causes(ref('members'), 'member_email', 'Duplicate member_email in members') }}
```

| Argument | Meaning |
|---|---|
| `relation` | The table to check |
| `key` | The column that should be unique, or an expression such as `concat(member_id, '-', book_id)` |
| `control` | The name of the check, shown in the sheet and in Slack |
| `filter` | Optional condition, such as `'member_email is not null'` |

Use `union all` to run several checks in one model. The macro uses Snowflake functions, so it doesn't work on other warehouses. The `{% ... %}` syntax only works in dbt, not in a Snowflake worksheet.

## BigQuery

1. Replace `my_project.my_dataset` in the first line of the procedure and run the file once.
2. Call it:

```sql
-- One line for the whole table, with a ready-to-post message
call `my_project.my_dataset.find_duplicate_causes`('my_project.my_dataset.members', 'member_id', 'summary');

-- One line per duplicated ID
call `my_project.my_dataset.find_duplicate_causes`('my_project.my_dataset.members', 'member_id', 'detail');
```

The procedure accepts one ID column and must be in the same region as the table.

## Slack message

The script reads a Google Sheet with two tabs:

| Tab | Content |
|---|---|
| `weekly-extract` | The output of the dbt model, with its headers: `control`, `value`, `nb_rows`, `caused_by`, `differences` |
| `summary` | In column A, from row 2: the names of the checks to show, written exactly as in the model |

1. Load the output of the model into `weekly-extract` with the sync tool of your choice.
2. In the sheet, open **Extensions > Apps Script** and paste `data_police.gs`.
3. Create a Slack [incoming webhook](https://api.slack.com/messaging/webhooks) and save its URL in **Project settings > Script properties**, under the name `slack-webhook`.
4. Run `previewDataPolice` to see the message in the logs without sending it.
5. Run `sendDataPolice` to post it, then add a weekly trigger.

Never put the webhook URL in the code: anyone who has it can post in your channel.

## Good to know

- **A column that differs is a clue, not always the root cause.** `updated_at` often appears simply because it changes with every update.
- **Personal data:**
  - The dbt macro replaces the values of columns whose name contains `PII`, `EMAIL`, `NAME`, `PHONE`, `ADDRESS` or `IBAN` with `[hidden]`. Adapt this list to your own column names.
  - The duplicated key itself is always shown, even when it is an email.
  - The BigQuery `detail` mode hides nothing.
  - The Slack message contains only counts and column names.
- **Cost:** every column of the table is read, so try it on a small table first.
