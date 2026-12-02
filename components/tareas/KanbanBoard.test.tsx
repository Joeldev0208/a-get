import { beforeEach, describe, expect, it, vi } from "vitest";
import { render } from "@testing-library/react";
import KanbanBoard from "./KanbanBoard";

const { useDroppableMock } = vi.hoisted(() => ({
  useDroppableMock: vi.fn(),
}));

vi.mock("@dnd-kit/core", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@dnd-kit/core")>();
  return { ...actual, useDroppable: useDroppableMock };
});

vi.mock("react-i18next", () => ({
  useTranslation: () => ({ t: (key: string) => key, i18n: { language: "en" } }),
}));

describe("Project KanbanBoard", () => {
  beforeEach(() => {
    useDroppableMock.mockReturnValue({ setNodeRef: vi.fn(), isOver: false });
  });

  it("registers every column as a drop target, including empty columns", () => {
    render(
      <KanbanBoard
        tareas={[]}
        proyectoId="project-1"
        onMoverTarea={vi.fn()}
        onNuevaTarea={vi.fn()}
      />,
    );

    expect(useDroppableMock).toHaveBeenCalledTimes(4);
    for (const id of ["pendientes", "en_progreso", "en_revision", "completadas"]) {
      expect(useDroppableMock).toHaveBeenCalledWith({ id });
    }
  });
});
