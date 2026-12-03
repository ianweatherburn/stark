import { jsx as _jsx } from "react/jsx-runtime";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { MutationCache, QueryCache, QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { BrowserRouter } from "react-router";
import { App } from "./App";
import { startTheme } from "./lib/theme";
import "./index.css";
startTheme();
// A 401 from any call means the session ended (expired, revoked or signed out elsewhere). Marking
// the person signed out makes the auth gate send them to the sign-in page.
function handleAuthError(error) {
    if (error.status === 401) {
        queryClient.setQueryData(["me"], { signedIn: false });
    }
}
const queryClient = new QueryClient({
    queryCache: new QueryCache({ onError: handleAuthError }),
    mutationCache: new MutationCache({ onError: handleAuthError }),
    defaultOptions: {
        queries: {
            retry: (count, error) => {
                const status = error.status;
                if (status === 401 || status === 403 || status === 404)
                    return false;
                return count < 2;
            },
            refetchOnWindowFocus: true,
        },
    },
});
createRoot(document.getElementById("root")).render(_jsx(StrictMode, { children: _jsx(QueryClientProvider, { client: queryClient, children: _jsx(BrowserRouter, { children: _jsx(App, {}) }) }) }));
