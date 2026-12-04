//
//  DroneGuard-Bridging-Header.h
//  DroneGuard
//
//  Bruecke zwischen Objective-C (DJI SDK, DJIWidget) und Swift.
//
//  DJIWidget ist ein reiner Quell-Pod und liefert deshalb *kein* Swift-Modul -
//  die Objective-C-Typen daraus sind nur ueber diese Bruecke sichtbar.
//  DJISDK dagegen ist ein echtes Framework und wird direkt mit `import DJISDK`
//  verwendet, genau wie im offiziellen DJI-Beispielprojekt.
//

#ifndef DroneGuard_Bridging_Header_h
#define DroneGuard_Bridging_Header_h

#import "DJIWidget/DJIWidget.h"
#import "DJISDK/DJISDK.h"
#import "DroneGuardCompat.h"

#endif /* DroneGuard_Bridging_Header_h */
