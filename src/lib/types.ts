export type Person = {
  id: number;
  username: string;
  displayName: string;
  avatar: string;
  mood: string;
  bio?: string;
  publicKey: string;
};

export type Me = Person & { bio: string };

export type LastMsg = {
  id: number;
  senderId: number;
  ciphertext: string;
  iv: string;
  createdAt: string;
};

export type ChatItem = {
  user: Person;
  nickname: string | null;
  pinned: boolean;
  blocked: boolean;
  streak: number;
  last: LastMsg | null;
};

export type Msg = {
  id: number;
  senderId: number;
  ciphertext: string;
  iv: string;
  pinned: boolean;
  starred: boolean;
  createdAt: string;
};

export async function api<T = unknown>(url: string, init?: RequestInit): Promise<T> {
  const res = await fetch(url, {
    ...init,
    headers: { "Content-Type": "application/json", ...(init?.headers ?? {}) },
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error((data as { error?: string }).error ?? "Request failed");
  return data as T;
}
