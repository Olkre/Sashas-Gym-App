import type { CSSProperties } from 'react'
import bolt from './glyphs/bolt.svg?inline'
import calendar from './glyphs/calendar.svg?inline'
import coach from './glyphs/coach.svg?inline'
import finishFlag from './glyphs/finish-flag.svg?inline'
import flame from './glyphs/flame.svg?inline'
import home from './glyphs/home.svg?inline'
import next from './glyphs/next.svg?inline'
import previous from './glyphs/previous.svg?inline'
import profile from './glyphs/profile.svg?inline'
import training from './glyphs/training.svg?inline'
import playCircle from './glyphs/play-circle.svg?inline'
import stopCircle from './glyphs/stop-circle.svg?inline'
import timer from './glyphs/timer.svg?inline'
import check from './glyphs/check.svg?inline'
import close from './glyphs/close.svg?inline'
import plus from './glyphs/plus.svg?inline'
import minus from './glyphs/minus.svg?inline'
import copy from './glyphs/copy.svg?inline'
import more from './glyphs/more.svg?inline'
import expand from './glyphs/expand.svg?inline'
import search from './glyphs/search.svg?inline'
import filter from './glyphs/filter.svg?inline'
import settings from './glyphs/settings.svg?inline'
import trash from './glyphs/trash.svg?inline'
import edit from './glyphs/edit.svg?inline'
import exportFile from './glyphs/export.svg?inline'
import photo from './glyphs/photo.svg?inline'
import camera from './glyphs/camera.svg?inline'
import clipboard from './glyphs/clipboard.svg?inline'
import heart from './glyphs/heart.svg?inline'
import clock from './glyphs/clock.svg?inline'
import dumbbell from './glyphs/dumbbell.svg?inline'
import layers from './glyphs/layers.svg?inline'
import weight from './glyphs/weight.svg?inline'
import trophy from './glyphs/trophy.svg?inline'
import grip from './glyphs/grip.svg?inline'
import note from './glyphs/note.svg?inline'
import arrowUp from './glyphs/arrow-up.svg?inline'
import arrowDown from './glyphs/arrow-down.svg?inline'
import backspace from './glyphs/backspace.svg?inline'
import sparkles from './glyphs/sparkles.svg?inline'
import bed from './glyphs/bed.svg?inline'
import trend from './glyphs/trend.svg?inline'
import personAdd from './glyphs/person-add.svg?inline'
import people from './glyphs/people.svg?inline'
import handRaised from './glyphs/hand-raised.svg?inline'
import target from './glyphs/target.svg?inline'
import ruler from './glyphs/ruler.svg?inline'
import chartBar from './glyphs/chart-bar.svg?inline'
import undo from './glyphs/undo.svg?inline'
import sfArrowRight from './glyphs/sf-arrow-right.svg?inline'
import sfCalendar from './glyphs/sf-calendar.svg?inline'
import sfCameraViewfinder from './glyphs/sf-camera-viewfinder.svg?inline'
import sfChartBar from './glyphs/sf-chart-bar.svg?inline'
import sfCheckmark from './glyphs/sf-checkmark.svg?inline'
import sfChevronDown from './glyphs/sf-chevron-down.svg?inline'
import sfChevronLeft from './glyphs/sf-chevron-left.svg?inline'
import sfChevronRight from './glyphs/sf-chevron-right.svg?inline'
import sfCopyFill from './glyphs/sf-copy-fill.svg?inline'
import sfDeleteLeftFill from './glyphs/sf-delete-left-fill.svg?inline'
import sfFigureAdd from './glyphs/sf-figure-add.svg?inline'
import sfFilter from './glyphs/sf-filter.svg?inline'
import sfGrid from './glyphs/sf-grid.svg?inline'
import sfPlayCircleFill from './glyphs/sf-play-circle-fill.svg?inline'
import sfPlus from './glyphs/sf-plus.svg?inline'
import sfSearch from './glyphs/sf-search.svg?inline'
import sfSparkle from './glyphs/sf-sparkle.svg?inline'
import sfSparkles from './glyphs/sf-sparkles.svg?inline'
import sfStopCircleFill from './glyphs/sf-stop-circle-fill.svg?inline'
import sfTimer from './glyphs/sf-timer.svg?inline'
import sfXmark from './glyphs/sf-xmark.svg?inline'
// Exact SF Symbol outlines (12 pt, semibold), cropped to their ink.
import symCalendar from './glyphs/sym-calendar.svg?inline'
import symChevronLeft from './glyphs/sym-chevron-left.svg?inline'
import symChevronRight from './glyphs/sym-chevron-right.svg?inline'
import symEllipsisCalendar from './glyphs/sym-ellipsis-calendar.svg?inline'
import './app-icon.css'

const glyphs = {
  bolt, calendar, coach, finishFlag, flame, home, next, previous, profile, training,
  playCircle, stopCircle, timer, check, close, plus, minus, copy, more, expand,
  search, filter, settings, trash, edit, exportFile, photo, camera, clipboard, heart,
  clock, dumbbell, layers, weight, trophy, grip, note, arrowUp, arrowDown, backspace,
  sparkles, bed, trend, personAdd, people, handRaised, target, ruler, chartBar, undo,
  // SF Symbol look-alikes, for screens that mirror the iOS app.
  sfArrowRight, sfCalendar, sfCameraViewfinder, sfChartBar, sfCheckmark, sfChevronDown, sfChevronLeft, sfChevronRight, sfCopyFill, sfDeleteLeftFill, sfFigureAdd, sfFilter, sfGrid, sfPlayCircleFill, sfPlus, sfSearch, sfSparkle, sfSparkles, sfStopCircleFill, sfTimer, sfXmark,
  symCalendar, symChevronLeft, symChevronRight, symEllipsisCalendar,
}

export function AppIcon({ name, size = 20, className, style }: {
  name: keyof typeof glyphs
  size?: number
  className?: string
  style?: CSSProperties
}) {
  return <span
    className={className ? `sgym-icon ${className}` : 'sgym-icon'}
    data-icon={name}
    aria-hidden="true"
    style={{ ...style, '--sgym-icon-source': `url("${glyphs[name]}")`, '--sgym-icon-size': `${size}px` } as CSSProperties}
  />
}
