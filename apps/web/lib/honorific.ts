// «اللقب» قبل الاسم في الرسميات (spec/45، D127): «د. أحمد محمد». الاسم نفسه لا يتغيّر.
export const withHonorific = (name: string, honorific?: string | null) => (honorific?.trim() ? `${honorific.trim()} ${name}` : name);
