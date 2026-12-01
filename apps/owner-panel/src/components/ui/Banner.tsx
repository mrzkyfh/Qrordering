import * as React from "react"
import { cn } from "@/lib/utils"

type BannerTone = "info" | "warning" | "success" | "danger" | "neutral"

const toneClasses: Record<BannerTone, string> = {
  info: "border-blue-200 bg-blue-100 text-blue-900",
  warning: "border-amber-200 bg-amber-100 text-amber-900",
  success: "border-green-200 bg-green-100 text-green-900",
  danger: "border-red-200 bg-red-100 text-red-900",
  neutral: "border-border bg-muted text-foreground",
}

interface BannerProps extends React.HTMLAttributes<HTMLDivElement> {
  tone?: BannerTone
  title?: string
}

function Banner({ className, tone = "info", title, children, ...props }: BannerProps) {
  return (
    <div
      role={tone === "danger" ? "alert" : "status"}
      className={cn("rounded-[14px] border px-4 py-3 text-sm", toneClasses[tone], className)}
      {...props}
    >
      {title && <p className="font-semibold">{title}</p>}
      {children && <div className={cn(title && "mt-1")}>{children}</div>}
    </div>
  )
}

export { Banner }
