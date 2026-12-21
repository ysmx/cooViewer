//
//  XADItem.h
//  cooViewer
//
//  Created by coo on 08/01/20.
//  Copyright 2008 coo. All rights reserved.
//

#import <Cocoa/Cocoa.h>
#import <XADMaster/XADArchive.h>


@interface XADItem : NSObject {

	NSString *path;
	XADArchive *archive;
	int index;
}
- (id)initWithArchive:(XADArchive *)source index:(int)entry;
-(NSString*)path;
-(NSData*)data;
@end
