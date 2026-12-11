(function () {
    const marker = "#reynard-webauthn=";
    if (!location.hash.startsWith(marker)) {
        return;
    }

    function base64URLToBytes(value) {
        const binary = atob(value.replace(/-/g, "+").replace(/_/g, "/"));
        return Uint8Array.from(binary, character => character.charCodeAt(0));
    }

    function bytesToBase64URL(buffer) {
        const binary = String.fromCharCode(...new Uint8Array(buffer));
        return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    }

    const request = JSON.parse(new TextDecoder().decode(base64URLToBytes(location.hash.slice(marker.length))));
    history.replaceState(history.state, "", location.href.slice(0, location.href.indexOf("#")));

    function returnToBrowser(name, value) {
        document.addEventListener("visibilitychange", () => {
            if (document.hidden) {
                browser.runtime.sendMessage("closeTab");
            }
        });
        location.href = "reynard://webauthn?id=" + encodeURIComponent(request.id) + "&" + name + "=" + encodeURIComponent(value);
    }

    function withBinaryID(descriptor) {
        return Object.assign({}, descriptor, { id: base64URLToBytes(descriptor.id) });
    }

    function publicKeyOptions() {
        const options = JSON.parse(request.options);
        delete options.extensions;
        options.challenge = base64URLToBytes(options.challenge);

        if (request.type === "create") {
            options.user.id = base64URLToBytes(options.user.id);
            options.excludeCredentials = (options.excludeCredentials || []).map(withBinaryID);
        } else {
            options.allowCredentials = (options.allowCredentials || []).map(withBinaryID);
        }
        return options;
    }

    function credentialJSON(credential) {
        const response = credential.response;
        const json = {
            id: credential.id,
            rawId: bytesToBase64URL(credential.rawId),
            type: credential.type,
            authenticatorAttachment: credential.authenticatorAttachment,
            response: {
                clientDataJSON: bytesToBase64URL(response.clientDataJSON),
            },
        };

        if (request.type === "create") {
            json.response.attestationObject = bytesToBase64URL(response.attestationObject);
            json.response.transports = response.getTransports();
        } else {
            json.response.authenticatorData = bytesToBase64URL(response.authenticatorData);
            json.response.signature = bytesToBase64URL(response.signature);
            if (response.userHandle) {
                json.response.userHandle = bytesToBase64URL(response.userHandle);
            }
        }
        return json;
    }

    window.stop();

    const root = document.documentElement || document.appendChild(document.createElement("html"));
    root.replaceChildren(document.createElement("head"), document.createElement("body"));
    document.title = location.hostname;
    document.body.style.cssText = "margin:0;min-height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:20px;padding:24px;box-sizing:border-box;background:#f2f2f7;color:#000;font:17px -apple-system,sans-serif;text-align:center;";

    const viewport = document.createElement("meta");
    viewport.name = "viewport";
    viewport.content = "width=device-width,initial-scale=1";
    document.head.append(viewport);

    const title = document.createElement("div");
    title.style.cssText = "font-size:22px;font-weight:600;";
    title.textContent = "Sign in to " + location.hostname;

    const message = document.createElement("div");
    message.style.color = "#6e6e73";
    message.textContent = "Reynard is requesting your passkey.";

    const cancelButton = document.createElement("button");
    cancelButton.textContent = "Cancel";
    cancelButton.style.cssText = "border:0;border-radius:12px;padding:12px 24px;background:#007aff;color:#fff;font:17px -apple-system,sans-serif;";
    cancelButton.addEventListener("click", () => returnToBrowser("error", "NotAllowedError"));

    document.body.append(title, message, cancelButton);

    function finish(text, name, value) {
        message.textContent = text;
        cancelButton.remove();
        returnToBrowser(name, value);
    }

    if (location.origin !== request.origin) {
        finish("This page is not the one Reynard asked to sign in to.", "error", "SecurityError");
        return;
    }

    function requestCredential() {
        const publicKey = publicKeyOptions();
        const credential = request.type === "create" ? navigator.credentials.create({ publicKey }) : navigator.credentials.get({ publicKey });
        credential.then(
            result => finish("Your passkey is ready.", "response", JSON.stringify(credentialJSON(result))),
            error => finish(error.name + ": " + error.message, "error", error.name)
        );
    }

    if (document.hasFocus()) {
        requestCredential();
    } else {
        window.addEventListener("focus", requestCredential, { once: true });
    }
})();
