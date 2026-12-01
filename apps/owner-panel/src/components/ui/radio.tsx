import * as React from "react"
import { cn } from "@/lib/utils"

const Radio = React.forwardRef<HTMLInputElement, React.ComponentProps<"input">>(
  ({ className, type: _type, ...props }, ref) => (
    <input
      ref={ref}
      type="radio"
      className={cn("h-5 w-5 accent-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-50", className)}
      {...props}
    />
  ),
)
Radio.displayName = "Radio"

export { Radio }
