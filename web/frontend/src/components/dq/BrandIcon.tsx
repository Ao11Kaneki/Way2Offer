interface BrandIconProps {
  size?: number
  className?: string
}

export function BrandIcon({ size = 76, className = '' }: BrandIconProps) {
  return (
    <img
      src="/way2offer-icon.png"
      alt="Way2Offer"
      width={size}
      height={size}
      draggable={false}
      className={`select-none object-contain ${className}`}
      style={{ width: size, height: size }}
    />
  )
}
