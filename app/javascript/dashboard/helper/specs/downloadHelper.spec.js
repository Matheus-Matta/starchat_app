import * as XLSX from 'xlsx';
import { generateFileName, downloadXlsFile } from '../downloadHelper';

// writeFile has to be replaced at the module boundary: spyOn cannot redefine a
// read-only ESM export.
vi.mock('xlsx', async importOriginal => {
  const actual = await importOriginal();
  return { ...actual, writeFile: vi.fn() };
});

describe('#generateFileName', () => {
  it('should generate the correct file name', () => {
    expect(generateFileName({ type: 'csat', to: 1652812199 })).toEqual(
      'csat-report-17-05-2022.csv'
    );

    expect(
      generateFileName({ type: 'csat', to: 1652812199, businessHours: true })
    ).toEqual('csat-report-17-05-2022-business-hours.csv');
  });
});

describe('#downloadXlsFile', () => {
  beforeEach(() => {
    XLSX.writeFile.mockClear();
  });

  it('keeps date-like CSV cells as plain text instead of corrupting them into Excel serial numbers', () => {
    const csv = 'Date,Name,Count\n2026-06-08,Joao,1\n2026-06-09,Joao,42\n';

    downloadXlsFile('report.csv', csv);

    const wb = XLSX.writeFile.mock.calls[0][0];
    const sheet = wb.Sheets[wb.SheetNames[0]];

    expect(sheet.A2).toMatchObject({ t: 's', v: '2026-06-08' });
    expect(sheet.A3).toMatchObject({ t: 's', v: '2026-06-09' });
    expect(sheet.C2).toMatchObject({ t: 'n', v: 1 });
    expect(sheet.C3).toMatchObject({ t: 'n', v: 42 });
  });

  it('keeps IDs with leading zeros as text and still reads zero and decimals as numbers', () => {
    downloadXlsFile('report.csv', 'Document,Count,Value\n01234567890,0,0.5\n');

    const wb = XLSX.writeFile.mock.calls[0][0];
    const sheet = wb.Sheets[wb.SheetNames[0]];

    expect(sheet.A2).toMatchObject({ t: 's', v: '01234567890' });
    expect(sheet.B2).toMatchObject({ t: 'n', v: 0 });
    expect(sheet.C2).toMatchObject({ t: 'n', v: 0.5 });
  });

  it('drops the quote that keeps a CSV cell from running as a formula, keeping the cell as text', () => {
    downloadXlsFile('report.csv', "Name,Note\n'+55 11 99999-0000,'it's fine\n");

    const wb = XLSX.writeFile.mock.calls[0][0];
    const sheet = wb.Sheets[wb.SheetNames[0]];

    expect(sheet.A2).toMatchObject({ t: 's', v: '+55 11 99999-0000' });
    expect(sheet.B2).toMatchObject({ t: 's', v: "'it's fine" });
  });

  it('replaces the .csv extension with .xlsx', () => {
    downloadXlsFile('report.csv', 'A,B\n1,2\n');

    expect(XLSX.writeFile.mock.calls[0][1]).toEqual('report.xlsx');
  });
});
