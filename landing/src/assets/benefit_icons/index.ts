import bolt from "./bolt.png";
import boltSilhouette from "./bolt_silhouette.png";
import friends from "./friends.png";
import friendsSilhouette from "./friends_silhouette.png";
import timer from "./timer.png";
import timerSilhouette from "./timer_silhouette.png";

/** LiquidMetal texture sources for benefit card shaders. */
export const benefitMetalImages = {
	bolt: bolt.src,
	friends: friends.src,
	timer: timer.src,
} as const;

/** White silhouette masks for benefit card shaders. */
export const benefitSilhouetteImages = {
	bolt: boltSilhouette.src,
	friends: friendsSilhouette.src,
	timer: timerSilhouette.src,
} as const;
