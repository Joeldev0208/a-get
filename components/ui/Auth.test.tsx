import { act, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import Auth from "./Auth";

const mocks = vi.hoisted(() => ({
  signUp: vi.fn(),
}));

vi.mock("@/lib/supabase", () => ({
  supabase: { auth: { signUp: mocks.signUp } },
}));

vi.mock("next/navigation", () => ({
  useSearchParams: () => new URLSearchParams(),
}));

vi.mock("react-i18next", () => ({
  useTranslation: () => ({ t: (key: string) => key }),
}));

describe("Auth registration", () => {
  const onSuccess = vi.fn();

  beforeEach(() => {
    vi.useFakeTimers();
    mocks.signUp.mockReset();
    onSuccess.mockReset();
  });

  afterEach(() => {
    vi.clearAllTimers();
    vi.useRealTimers();
  });

  function fillRegistrationForm() {
    fireEvent.click(screen.getByRole("button", { name: "auth.registerLink" }));
    fireEvent.change(screen.getByPlaceholderText("auth.namePlaceholder"), {
      target: { value: "Ada Lovelace" },
    });
    fireEvent.change(screen.getByPlaceholderText("auth.emailPlaceholder"), {
      target: { value: "ada@example.com" },
    });
    fireEvent.change(screen.getByPlaceholderText("auth.passwordPlaceholder"), {
      target: { value: "secure-password" },
    });
  }

  it("continues into the app when signup returns a session", async () => {
    mocks.signUp.mockResolvedValue({
      data: { session: { access_token: "session-token" } },
      error: null,
    });
    render(
      <Auth isOpen onClose={vi.fn()} onSuccess={onSuccess} />
    );

    fillRegistrationForm();
    await act(async () => {
      fireEvent.click(screen.getByRole("button", { name: "auth.registerButton" }));
    });

    expect(mocks.signUp).toHaveBeenCalledWith(
      expect.objectContaining({
        options: expect.objectContaining({
          emailRedirectTo: expect.stringMatching(/\/auth\/callback$/),
        }),
      })
    );
    expect(onSuccess).toHaveBeenCalledOnce();
  });

  it("asks the user to confirm email when signup returns no session", async () => {
    mocks.signUp.mockResolvedValue({ data: { session: null }, error: null });
    render(
      <Auth isOpen onClose={vi.fn()} onSuccess={onSuccess} />
    );

    fillRegistrationForm();
    await act(async () => {
      fireEvent.click(screen.getByRole("button", { name: "auth.registerButton" }));
    });

    expect(screen.getByRole("status")).toHaveTextContent("auth.confirmEmail");
    expect(onSuccess).not.toHaveBeenCalled();
  });
});
