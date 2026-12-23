#pragma once

#if defined(__GNUC__) || defined(__clang__)
#define foreach(element, collection) for(element : collection)	
#else
#define foreach(element, collection) for each(element in collection)
#endif
