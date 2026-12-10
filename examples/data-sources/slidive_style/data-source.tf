# CSS declarations for a component card, a group frame or a slide.
data "slidive_style" "critical" {
  name = "critical"
  css  = "--accent: #f43f5e; border-width: 2px;"
}

# For a relation the CSS styles the SVG line.
data "slidive_style" "dashed" {
  name = "dashed"
  css  = "stroke-dasharray: 6 4;"
}

# Longer styles can live in a file: css = file("${path.module}/card.css")
