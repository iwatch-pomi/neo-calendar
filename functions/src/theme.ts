// 返事の口調：やさしい（soft）／ストイック（stoic・コーチの口調）。アプリの AI の設定で選ぶ

export type Theme = "soft" | "stoic";

/** 時間帯：朝 5〜11時／昼 11〜17時／夕方 17〜21時／夜 21〜5時 */
export type TimeSlot = "morning" | "day" | "evening" | "night";
export const TIME_SLOTS: TimeSlot[] = ["morning", "day", "evening", "night"];
