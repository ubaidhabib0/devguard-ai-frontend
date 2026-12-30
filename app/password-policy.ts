export const passwordHint = "Use 6–128 characters with uppercase and lowercase letters, a number and a special character (such as ! or #).";
export const passwordRules = {
  minLength: 6,
  pattern: String.raw`(?=.*[a-z])(?=.*[A-Z])(?=.*[0-9])(?=.*[\x21-\x2F\x3A-\x40\x5B-\x60\x7B-\x7E]).{6,128}`,
  title: passwordHint,
};
