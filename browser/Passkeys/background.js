browser.runtime.onMessage.addListener((message, sender) => {
    if (message === "closeTab" && sender.tab) {
        browser.tabs.remove(sender.tab.id);
    }
});
