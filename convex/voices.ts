/**
 * The voices Mote can speak in. Kept free of imports: both the settings
 * definitions and the speech endpoint read it, and they also read each other.
 *
 * `system` is not synthesized on the server: it means the phone's own offline
 * voice, which the app also falls back to whenever the server can't be reached.
 */
export const SYSTEM_VOICE = "system";

/** Voices a person can switch between by asking. Ids are OpenAI's. */
export const VOICES = [
  { id: "marin", name: "Marin" },
  { id: "cedar", name: "Cedar" },
  { id: "coral", name: "Coral" },
  { id: "sage", name: "Sage" },
  { id: "ash", name: "Ash" },
  { id: "ballad", name: "Ballad" },
  { id: "verse", name: "Verse" },
  { id: "nova", name: "Nova" },
] as const;

export const DEFAULT_VOICE = "marin";

export const VOICE_OPTIONS = [
  ...VOICES.map((voice) => ({ value: voice.id as string, label: voice.name as string })),
  { value: SYSTEM_VOICE, label: "The phone's built-in voice" },
];
