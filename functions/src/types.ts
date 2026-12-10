export type Energy = "HIGH" | "MEDIUM" | "LOW";

/**
 * AI が扱う予定。start/end は UTC の ISO 文字列。
 * NeoCalendar の Block（users/{uid}/blocks）を、AI に見せやすい形にしたもの
 */
export type Block = {
  id: string;
  title: string;
  start: string;
  end: string;
  /** AI が動かせる予定か（ずらせる予定で、Google から取り込んだものでも完了したものでもない） */
  ai: boolean;
  /** 完了した予定（動かさない） */
  done?: boolean;
  /** ToDo から入れた予定なら、その ToDo の id */
  todoId?: string;
  allDay?: boolean;
  /** 毎日のルーティンの1回分（NeoCalendar には無いが、ほかのロジックとの互換のために残す） */
  routine?: boolean;
  energy?: Energy;
};

export type BlockInput = {
  title: string;
  start: string;
  end: string;
  energy?: Energy;
  todoId?: string;
};

export type BlockPatch = Partial<Omit<BlockInput, "todoId">>;

/** 受信箱（まだ予定に入れていない）の ToDo */
export type InboxTodo = {
  id: string;
  title: string;
  estimateMin: number;
  /** 0=低, 1=中, 2=高 */
  priority: number;
  due?: string;
};

export type ChatMessage = { role: "user" | "assistant"; content: string };
