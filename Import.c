#include <sys/types.h>
#include "Import.h"
#include <libxml/HTMLparser.h>
#include <string.h>

static int named(xmlNode *node,const char *name) {
    return xmlStrcasecmp(node->name, BAD_CAST name)==0;
}
static xmlNode *findTag(xmlNode *n,const char *name) {
    for(;n;n=n->next) {
        if(named(n,name)) return n;
        xmlNode *hit=findTag(n->children,name);
        if(hit) return hit;
    }
    return NULL;
}
static int hidden(xmlNode *n) {
    if (xmlHasProp(n,BAD_CAST "hidden")) return 1;
    xmlChar *attr=xmlGetProp(n,BAD_CAST "aria-hidden");
    int result=attr && !xmlStrcasecmp(attr,BAD_CAST "true");
    xmlFree(attr);
    return result;
}
static void collect(xmlNode *n,xmlBuffer *out,int web) {
    for(;n;n=n->next) {
        if(n->type==XML_TEXT_NODE) {
            for(xmlChar *p=n->content;p && *p;p++)
                xmlBufferAdd(out,*p=='\n'||*p=='\r'?BAD_CAST " ":p,1);
            continue;
        }
        if(n->type!=XML_ELEMENT_NODE || named(n,"script") || named(n,"style") ||
           named(n,"nav") || named(n,"footer") || named(n,"noscript") ||
           (web && (named(n,"form") || named(n,"aside") || named(n,"button") || hidden(n))) ||
           named(n,"head") || named(n,"svg") || named(n,"template")) continue;
        int block=named(n,"p")||named(n,"div")||named(n,"li")||named(n,"br")||
            named(n,"section")||named(n,"article")||named(n,"tr")||named(n,"td")||named(n,"blockquote")||n->name[0]=='h';
        if(block) xmlBufferCat(out,BAD_CAST "\n");
        collect(n->children,out,web);
        if(block) xmlBufferCat(out,BAD_CAST "\n");
    }
}
char *article(const void *bytes,int length,int web) {
    htmlDocPtr doc=htmlReadMemory(bytes,length,NULL,"UTF-8",
        HTML_PARSE_NONET|HTML_PARSE_NOERROR|HTML_PARSE_NOWARNING|HTML_PARSE_RECOVER);
    if(!doc) return NULL;
    xmlNode *root=xmlDocGetRootElement(doc), *content=findTag(root,"main");
    if(!content) content=findTag(root,"article");
    xmlBuffer *out=xmlBufferCreate();
    if(content && web) {
        xmlNode *after=content->next;
        content->next=NULL;
        collect(content,out,web);
        content->next=after;
    } else collect(content?content:root,out,web);
    char *result=strdup((const char *)xmlBufferContent(out));
    xmlBufferFree(out);
    xmlFreeDoc(doc);
    return result;
}

// The prototype targets a local Mac. Fail closed if this legacy macOS
// profile is unavailable. Child processes inherit the restriction.
#include <sandbox.h>
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
int restrictNetwork(void) {
    char *error = NULL;
    int status = sandbox_init(kSBXProfileNoNetwork, SANDBOX_NAMED, &error);
    if(error) sandbox_free_error(error);
    return status;
}
#pragma clang diagnostic pop
