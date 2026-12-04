import fromUnixTime from 'date-fns/fromUnixTime';
import format from 'date-fns/format';
import * as XLSX from 'xlsx';

export const downloadCsvFile = (fileName, content) => {
  const contentType = 'data:text/csv;charset=utf-8;';
  const blob = new Blob([content], { type: contentType });
  const url = URL.createObjectURL(blob);

  const link = document.createElement('a');
  link.setAttribute('download', fileName);
  link.setAttribute('href', url);
  link.click();
  return link;
};

// Plain numeric strings (e.g. "42") read back as real numbers so they stay
// sortable/summable in Excel, same as before. Anything else (dates, IDs with
// leading zeros, formatted durations) stays exactly as the CSV wrote it.
const NUMERIC_CELL_REGEX = /^-?(0|[1-9]\d*)(\.\d+)?$/;
// A CSV keeps a cell that would run as a formula from running with a leading quote. An .xlsx cell
// written as text never runs, so there the quote would only show.
const FORMULA_GUARD_REGEX = /^'[=+\-@\t\r]/;

// SheetJS auto-detects date-like strings (e.g. "2026-06-08") and converts them to
// Excel's serial date number, but does so using local-time math, shifting the value
// by the browser's UTC offset (e.g. it becomes 46180.875 instead of a clean integer).
// Reading with `raw: true` keeps every cell as the literal CSV text, avoiding that
// corruption; we then restore plain numbers ourselves so counts/metrics are unaffected.
export const downloadXlsFile = (fileName, csvContent) => {
  const wb = XLSX.read(csvContent, { type: 'string', raw: true });
  wb.SheetNames.forEach(sheetName => {
    const sheet = wb.Sheets[sheetName];
    Object.keys(sheet).forEach(cellRef => {
      if (cellRef.startsWith('!')) return;
      const cell = sheet[cellRef];
      if (cell.t === 's' && NUMERIC_CELL_REGEX.test(cell.v)) {
        cell.t = 'n';
        cell.v = Number(cell.v);
      } else if (cell.t === 's' && FORMULA_GUARD_REGEX.test(cell.v)) {
        cell.v = cell.v.slice(1);
        delete cell.w;
      }
    });
  });

  const xlsxFileName = fileName.replace(/\.csv$/, '.xlsx');
  XLSX.writeFile(wb, xlsxFileName);
};

export const downloadBlobFile = (fileName, blob) => {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.setAttribute('download', fileName);
  link.setAttribute('href', url);
  link.click();
  URL.revokeObjectURL(url);
};

export const downloadTextFile = (fileName, content) => {
  const blob = new Blob([content], { type: 'text/plain;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.setAttribute('download', fileName);
  link.setAttribute('href', url);
  link.click();
  URL.revokeObjectURL(url);
};

export const generateFileName = ({ type, to, businessHours = false }) => {
  let name = `${type}-report-${format(fromUnixTime(to), 'dd-MM-yyyy')}`;
  if (businessHours) {
    name = `${name}-business-hours`;
  }
  return `${name}.csv`;
};
