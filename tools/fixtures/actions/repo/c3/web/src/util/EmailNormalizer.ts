export class EmailNormalizer {
  static normalize(input: string): string {
    const trimmed = input.trim();
    if (trimmed === "") {
      return "";
    }
    const at = trimmed.lastIndexOf("@");
    if (at < 0) {
      return trimmed;
    }
    const local = trimmed.slice(0, at);
    const domain = trimmed.slice(at + 1).toLowerCase();
    if (domain === "") {
      return local;
    }
    return local + "@" + domain;
  }
}
