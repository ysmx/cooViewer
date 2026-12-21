//
//  XADItem.m
//  cooViewer
//
//  Created by coo on 08/01/20.
//  Copyright 2008 coo. All rights reserved.
//

#import "XADItem.h"


@implementation XADItem

- (id)initWithArchive:(XADArchive *)source index:(int)entry
{
    self = [super init];
    if (self) {
		// The wrapper owns its entries. Retain only the shared archive handle.
		archive = [source retain];
		index = entry;
		path = [[archive nameOfEntry:index] retain];
	}
    return self;
}
- (void)dealloc
{
	if(path)[path release];
	[archive release];
	
	[super dealloc];
}

-(NSString*)path
{
	return path;
}
-(NSData*)data
{
	@synchronized (archive) {
		return [archive contentsOfEntry:index];
	}
}
@end
