import type { ReactNode } from 'react'
import {
  DndContext,
  PointerSensor,
  closestCenter,
  useSensor,
  useSensors,
  type DragEndEvent,
  type DraggableAttributes,
} from '@dnd-kit/core'
import { SortableContext, arrayMove, useSortable, verticalListSortingStrategy } from '@dnd-kit/sortable'
import { CSS } from '@dnd-kit/utilities'

export function SortableList({
  ids,
  disabled = false,
  onReorder,
  children,
}: {
  ids: string[]
  disabled?: boolean
  onReorder: (nextIDs: string[]) => void
  children: ReactNode
}) {
  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 6 } }))
  if (disabled || ids.length <= 1) return <>{children}</>

  const handleDragEnd = (event: DragEndEvent) => {
    const { active, over } = event
    if (!over || active.id === over.id) return
    const oldIdx = ids.indexOf(String(active.id))
    const newIdx = ids.indexOf(String(over.id))
    if (oldIdx < 0 || newIdx < 0) return
    onReorder(arrayMove(ids, oldIdx, newIdx))
  }

  return (
    <DndContext sensors={sensors} collisionDetection={closestCenter} onDragEnd={handleDragEnd}>
      <SortableContext items={ids} strategy={verticalListSortingStrategy}>
        {children}
      </SortableContext>
    </DndContext>
  )
}

export interface SortableRenderProps {
  attributes: DraggableAttributes
  listeners: Record<string, unknown> | undefined
  isDragging: boolean
}

export function SortableItem({
  id,
  disabled = false,
  className = '',
  children,
}: {
  id: string
  disabled?: boolean
  className?: string
  children: ReactNode | ((props: SortableRenderProps) => ReactNode)
}) {
  const { attributes, listeners, setNodeRef, transform, transition, isDragging } = useSortable({ id, disabled })
  const style = {
    transform: CSS.Transform.toString(transform),
    transition,
    zIndex: isDragging ? 20 : undefined,
    opacity: isDragging ? 0.65 : undefined,
  }
  const wholeRowProps = typeof children === 'function' ? {} : disabled ? {} : { ...attributes, ...listeners }
  return (
    <div ref={setNodeRef} style={style} className={className} {...wholeRowProps}>
      {typeof children === 'function' ? children({ attributes, listeners, isDragging }) : children}
    </div>
  )
}
