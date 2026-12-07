export class RegisterViewModel {
  email = "";
  emailError = "";

  onSubmit(): void {
    if (this.email === "") {
      this.emailError = "required";
      return;
    }
    this.emailError = "ok";
  }
}
