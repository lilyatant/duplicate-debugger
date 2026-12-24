// Weekly data quality message, posted in Slack from a Google Sheet.
// Script property to set: slack-webhook (Project settings > Script properties)
const WEBHOOK_PROPERTY = 'slack-webhook';
const EXTRACT_TAB = 'weekly-extract'; // output of the dbt model
const SUMMARY_TAB = 'summary'; // column A = controls to show in Slack
const MAX_CAUSES = 3;

// Run this one (or schedule it) to post in Slack
function sendDataPolice() {
  const url = PropertiesService.getScriptProperties().getProperty(WEBHOOK_PROPERTY);
  if (!url) throw new Error(WEBHOOK_PROPERTY + ' is missing in the script properties');

  const response = UrlFetchApp.fetch(url, {
    method: 'post',
    contentType: 'application/json',
    payload: JSON.stringify({ text: buildMessage() }),
    muteHttpExceptions: true
  });

  const host = url.split('/')[2];
  const code = response.getResponseCode();
  const body = response.getContentText();
  Logger.log('Sent to: ' + host + ' | Code: ' + code + ' | Answer: ' + body);
  if (code !== 200) throw new Error('Message not sent: ' + code + ' ' + body);
}

// This one only writes the message in the logs, nothing is sent
function previewDataPolice() {
  Logger.log(buildMessage());
}

function buildMessage() {
  const file = SpreadsheetApp.getActiveSpreadsheet();
  const rows = file.getSheetByName(EXTRACT_TAB).getDataRange().getValues();
  const header = rows.shift().map(function (h) { return String(h).toLowerCase(); });
  const col = {};
  ['control', 'value', 'nb_rows', 'caused_by'].forEach(function (name) {
    col[name] = header.indexOf(name);
    if (col[name] === -1) throw new Error('Column missing in ' + EXTRACT_TAB + ': ' + name);
  });

  // 1. Group the extract by control
  const stats = {};
  rows.forEach(function (row) {
    const control = row[col.control];
    if (!control) return;
    if (!stats[control]) stats[control] = { ids: 0, rows: 0, causes: {} };
    stats[control].ids += 1;
    stats[control].rows += Number(row[col.nb_rows]);
    String(row[col.caused_by] || '').split(', ').filter(String).forEach(function (cause) {
      stats[control].causes[cause] = (stats[control].causes[cause] || 0) + 1;
    });
  });

  // 2. One line per control listed in the summary tab
  const controls = file.getSheetByName(SUMMARY_TAB).getRange('A2:A').getValues()
    .map(function (row) { return row[0]; })
    .filter(String);
  const lines = controls.map(function (control) {
    return formatControl(control, stats[control] || { ids: 0, rows: 0, causes: {} });
  });

  return [
    ':police_car: *BIP-BIP Data Police is here.*',
    '',
    lines.join('\n'),
    '',
    'Look at <' + file.getUrl() + '|this file> for more details. Please fix them :unamused:.'
  ].join('\n');
}

function formatControl(control, s) {
  const isDuplicate = control.indexOf('Duplicate') === 0;
  if (!isDuplicate || s.rows === 0) return light(s.rows) + ' ' + s.rows + ' ' + control;

  const causes = Object.keys(s.causes).sort(function (a, b) {
    return s.causes[b] - s.causes[a] || a.localeCompare(b);
  });
  const shown = causes.slice(0, MAX_CAUSES).map(function (c) {
    return '`' + c + '` (' + s.causes[c] + ')';
  }).join(', ');
  const more = causes.length > MAX_CAUSES ? ', +' + (causes.length - MAX_CAUSES) + ' more' : '';

  return light(s.rows) + ' ' + s.ids + ' ' + control + ' (' + s.rows + ' rows)' +
    '\n        ↳ differs on: ' + shown + more;
}

// Colour limits, in number of rows: adjust them to your data
function light(n) {
  if (n === 0) return ':large_green_circle:';
  if (n <= 50) return ':large_yellow_circle:';
  if (n <= 200) return ':large_orange_circle:';
  return ':red_circle:';
}
