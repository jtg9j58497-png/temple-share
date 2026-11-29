import { PDFDocument } from "npm:pdf-lib@1.17.1";

export const MAX_PDF_BYTES = 5 * 1024 * 1024;

export async function isValidCardPdf(bytes: Uint8Array): Promise<boolean> {
  if (bytes.length < 8 || bytes.length > MAX_PDF_BYTES) return false;

  const decoder = new TextDecoder("windows-1252");
  const header = decoder.decode(bytes.subarray(0, 10));
  if (!/^%PDF-(?:1\.[0-7]|2\.0)(?:\r\n?|\n)/.test(header)) return false;

  const tailOffset = Math.max(0, bytes.length - 1024);
  const tail = decoder.decode(bytes.subarray(tailOffset));
  const trailer = /startxref[\t \r\n]+([0-9]{1,10})[\t \r\n]+%%EOF[\t \r\n]*$/.exec(tail);
  if (!trailer) return false;

  const xref = Number(trailer[1]);
  if (xref < 9 || xref >= tailOffset + trailer.index) return false;
  const target = decoder.decode(bytes.subarray(xref, xref + 64));
  if (!/^(?:xref[\t \r\n]|[0-9]+[\t ]+[0-9]+[\t ]+obj[\t \r\n<])/.test(target)) {
    return false;
  }

  try {
    const pdf = await PDFDocument.load(bytes, {
      throwOnInvalidObject: true,
      updateMetadata: false,
    });
    return pdf.getPageCount() > 0;
  } catch {
    return false;
  }
}
