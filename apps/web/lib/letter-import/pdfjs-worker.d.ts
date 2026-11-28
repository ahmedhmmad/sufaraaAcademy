// وحدة Worker في pdfjs بلا تعريفات أنواع؛ تُحمَّل في الخيط نفسه (globalThis.pdfjsWorker) في pdf.ts
declare module 'pdfjs-dist/legacy/build/pdf.worker.mjs' {
  export const WorkerMessageHandler: unknown;
}
