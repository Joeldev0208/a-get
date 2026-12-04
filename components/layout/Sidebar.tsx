"use client";

import Link from "next/link";
import Image from "next/image";
import { usePathname } from "next/navigation";
import { useTranslation } from "react-i18next";
import { cn } from "@/lib/utils";
import styles from "./layout.module.css";
import { obtenerPerfilActual } from "@/lib/services/empresa";
import { tieneAccesoModulo, type ModuloEmpresa, type RolUsuario } from "@/lib/types/empresa";
import {
  LayoutDashboard,
  Users,
  ClipboardList,
  ShoppingCart,
  Package,
  Settings,
  ChevronDown,
  ChevronRight,
  Clock,
} from "lucide-react";
import { useEffect, useState } from "react";

interface NavChild {
  href: string;
  labelKey: string;
  module: ModuloEmpresa;
}

interface NavSection {
  labelKey: string;
  href?: string;
  icon: any;
  children: NavChild[];
}

const navSections: NavSection[] = [
  {
    labelKey: "nav.inicio",
    href: "/inicio",
    icon: LayoutDashboard,
    children: [],
  },
  {
    labelKey: "nav.rrhh",
    icon: Users,
    children: [
      { href: "/rrhh/empleados", labelKey: "nav.empleados", module: "empleados" },
      { href: "/rrhh/asistencia", labelKey: "nav.asistencia", module: "asistencia" },
    ],
  },
  {
    labelKey: "nav.inventario",
    icon: Package,
    children: [
      { href: "/inventario/productos", labelKey: "nav.productos", module: "inventario" },
      { href: "/inventario/csv", labelKey: "nav.csv", module: "inventario" },
    ],
  },
  {
    labelKey: "nav.ventas",
    icon: ShoppingCart,
    children: [
      { href: "/ventas/pos", labelKey: "nav.pos", module: "pos" },
      { href: "/ventas/clientes", labelKey: "nav.clientes", module: "clientes" },
      { href: "/ventas/facturas", labelKey: "nav.facturas", module: "facturas" },
      { href: "/ventas/pagos", labelKey: "nav.pagos", module: "pagos" },
    ],
  },
  {
    labelKey: "nav.sesiones",
    icon: Clock,
    children: [
      { href: "/sesiones", labelKey: "nav.gestionSesiones", module: "sesiones" },
    ],
  },
  {
    labelKey: "nav.tareas",
    icon: ClipboardList,
    children: [
      { href: "/tareas/proyectos", labelKey: "nav.proyectos", module: "tareas" },
    ],
  },
  {
    labelKey: "nav.configuracion",
    icon: Settings,
    children: [
      { href: "/configuracion/empresa", labelKey: "nav.miEmpresa", module: "empresa" },
      { href: "/configuracion/usuarios", labelKey: "nav.usuarios", module: "usuarios" },
    ],
  },
];

export default function Sidebar() {
  const { t } = useTranslation();
  const pathname = usePathname();
  const [role, setRole] = useState<RolUsuario | null>(null);
  const [expandedSections, setExpandedSections] = useState<Record<string, boolean>>(() => {
    const expanded: Record<string, boolean> = {};
    navSections.forEach((section) => {
      const hasActiveChild = section.children.some((child) => pathname.startsWith(child.href));
      if (hasActiveChild) expanded[section.labelKey] = true;
    });
    return expanded;
  });

  useEffect(() => {
    let active = true;
    obtenerPerfilActual()
      .then((perfil) => {
        if (active) setRole(perfil?.rol ?? null);
      })
      .catch((error) => {
        console.error("Error loading sidebar role:", error);
      });
    return () => {
      active = false;
    };
  }, []);

  const toggleSection = (labelKey: string) => {
    setExpandedSections((prev) => ({ ...prev, [labelKey]: !prev[labelKey] }));
  };

  const isActive = (href: string) => {
    if (href === "/inicio") {
      return pathname === "/inicio" || pathname === "/";
    }
    return pathname.startsWith(href);
  };

  const visibleSections = navSections.map((section) => ({
    ...section,
    children: section.children.filter(
      (child) => role !== null && tieneAccesoModulo(role, child.module)
    ),
  })).filter((section) => section.href || section.children.length > 0);

  return (
    <aside className={styles.sidebar}>
      <div className={styles.sidebarLogo}>
        <Image
          src="/aget-logo.svg"
          alt=""
          width={32}
          height={32}
          className={styles.sidebarLogoImage}
        />
        <span>AGET</span>
      </div>
      <nav className={styles.sidebarNav}>
        {visibleSections.map((section) => {
          const hasChildren = section.children.length > 0;
          const isExpanded = expandedSections[section.labelKey] ?? hasChildren;

          if (!hasChildren && section.href) {
            return (
              <Link
                key={section.labelKey}
                href={section.href}
                className={cn(
                  styles.navItem,
                  isActive(section.href) && styles.navItemActive
                )}
              >
                <span className={styles.navIcon}>
                  <section.icon size={18} />
                </span>
                <span>{t(section.labelKey)}</span>
              </Link>
            );
          }

          return (
            <div key={section.labelKey} className={styles.navSection}>
              <button
                onClick={() => toggleSection(section.labelKey)}
                className={cn(styles.navItem, styles.navSectionToggle)}
              >
                <span className={styles.navIcon}>
                  <section.icon size={18} />
                </span>
                <span>{t(section.labelKey)}</span>
                <span className={styles.navChevron}>
                  {isExpanded ? (
                    <ChevronDown size={14} />
                  ) : (
                    <ChevronRight size={14} />
                  )}
                </span>
              </button>
              {isExpanded && (
                <div className={styles.navChildren}>
                  {section.children.map((child) => (
                    <Link
                      key={child.href}
                      href={child.href}
                      className={cn(
                        styles.navChildItem,
                        isActive(child.href) && styles.navChildItemActive
                      )}
                    >
                      {t(child.labelKey)}
                    </Link>
                  ))}
                </div>
              )}
            </div>
          );
        })}
      </nav>
    </aside>
  );
}
