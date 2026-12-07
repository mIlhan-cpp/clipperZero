function fillLogin(login) {
    if (window.top !== window || location.protocol !== "https:" || location.origin !== login.origin) {
        return "Open the saved HTTPS website before filling this login.";
    }
    const visible = field => !field.disabled && !field.readOnly && field.getClientRects().length > 0;
    const passwords = Array.from(document.querySelectorAll('input[type="password"]')).filter(visible);
    if (passwords.length !== 1 || passwords[0].autocomplete.includes("new-password")) {
        return "Open a sign-in form with one visible password field, or use Copy Password.";
    }
    const password = passwords[0];
    const container = password.form || document;
    const fields = Array.from(container.querySelectorAll("input")).filter(visible);
    const username = fields.find(field => field.autocomplete.split(" ").includes("username")) ||
        fields.filter(field => ["email", "text"].includes(field.type) &&
            (field.compareDocumentPosition(password) & Node.DOCUMENT_POSITION_FOLLOWING)).pop();
    const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set;
    function fill(field, value) {
        set.call(field, value);
        field.dispatchEvent(new Event("input", { bubbles: true }));
        field.dispatchEvent(new Event("change", { bubbles: true }));
    }
    if (username) fill(username, login.user);
    if (password.isConnected && location.origin === login.origin) fill(password, login.password);
    return "Filled. Review the form before signing in.";
}
