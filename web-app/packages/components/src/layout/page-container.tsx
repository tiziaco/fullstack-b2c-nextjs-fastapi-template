// The dashboard layout does not pad its content, so a full-bleed page (a map, a
// canvas) can fill it. Every other page wraps itself in this.
export function PageContainer({ children }: { children: React.ReactNode }) {
  return <div className="px-4 py-4 min-w-0">{children}</div>
}
