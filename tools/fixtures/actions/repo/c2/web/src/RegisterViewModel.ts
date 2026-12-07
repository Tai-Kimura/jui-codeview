export class RegisterViewModel {
  email = "";
  emailError = "";

  onSubmit(): void {
    if (this.email === "") {
      this.emailError = "required";
      return;
    }
    this.emailError = this.email.includes("@") ? "" : "format";
  }
}
