const { readFileSync } = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const source = readFileSync('Resources/fill.js', 'utf8');
class Input {
    constructor(type) { this.type = type; this.autocomplete = ''; this.isConnected = true; }
    set value(value) { this.entered = value; }
    getClientRects() { return [1]; }
    compareDocumentPosition() { return 4; }
    dispatchEvent() {}
}
const user = new Input('email'), pass = new Input('password');
const document = {querySelectorAll: selector => selector === 'input' ? [user, pass] : [pass]};
const location = {protocol:'https:', origin:'https://example.org'};
const window = {}; window.top = window;
const fill = vm.runInNewContext('(' + source + ')', {document, location, window, HTMLInputElement:Input, Node:{DOCUMENT_POSITION_FOLLOWING:4}, Event});
const login = {origin:location.origin, user:'tester', password:'dummy'};
assert.match(fill({...login, origin:'https://other.test'}), /saved HTTPS/);
assert.equal(pass.entered, undefined);
assert.match(fill(login), /Filled/);
assert.equal(pass.entered, login.password);
assert.equal(user.entered, login.user);
pass.autocomplete = 'new-password';
assert.match(fill(login), /sign-in form/);
console.log('Passed website mismatch, sign-in fill and new-password checks.');
