#define _GNU_SOURCE
#include <sys/prctl.h>
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/if_tun.h>
#include <net/if.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <unistd.h>

enum { MTU = 1400,  LIMIT = 65536 };
static unsigned slot;
static unsigned char client_ip[4]={10,90,0,2}, gateway[4]={10,90,0,1};
static char addr[2][16];
static void select_router(unsigned id){
    slot=id;client_ip[2]=gateway[2]=id;
    snprintf(addr[0],16,"10.90.%u.2",id);
    snprintf(addr[1],16,"10.90.%u.1",id);
}
static void fail(const char *s) {
    perror(s);
    exit(1);
}
static void stop(const char *s) {
    fprintf(stderr, "%s\n", s);
    exit(1);
}
static void nonblock(int fd) {
    if (fcntl(fd, F_SETFL, O_NONBLOCK) < 0)
        fail("fcntl");
}
#ifndef MOCK
static int device(void){
    struct ifreq r={0};
    snprintf(r.ifr_name,IFNAMSIZ,"wnr%u",slot);
    int fd=open("/dev/net/tun",O_RDWR|O_CLOEXEC);
    if(fd<0)fail("tun");
    r.ifr_flags=IFF_TUN|IFF_NO_PI;
    if(ioctl(fd,TUNSETIFF,&r)<0)fail("Router en uso o interfaz ausente");
    return fd;
}
#else
static int device(void){return atoi(getenv("MOCK_FD"));}
#endif
#include <openssl/ssl.h>
#include <openssl/err.h>
#include <openssl/rand.h>
#include <sys/wait.h>
static SSL *tls;

static void check(int ok,const char *msg){
    if(!ok){ERR_print_errors_fp(stderr);stop(msg);}
}
static void exact(char *buf,size_t n,int sendit){
    while(n){
        int r=sendit?SSL_write(tls,buf,n):SSL_read(tls,buf,n);
        check(r>0,"Error en intercambio HTTP");
        buf+=r;n-=r;
    }
}
static void header(char *buf){
    for(int i=0;i<4095;i++){
        exact(buf+i,1,0);
        if(!buf[i]) stop("Cabecera invalida");
        if(i>=3&&!memcmp(buf+i-3,"\r\n\r\n",4)){buf[i+1]=0;return;}
    }
    stop("Cabecera demasiado larga");
}
#include <openssl/hmac.h>
#include <netdb.h>
static volatile sig_atomic_t phase;
static void timeout_handler(int sig){
    (void)sig;
    static const char msg[][32]={"Timeout DNS\n","Timeout TCP\n","Timeout TLS\n","Timeout HTTP 101\n","Timeout AUTH\n"};
    const char *p=msg[phase];
    size_t n=0;while(p[n])n++;
    ssize_t ignored=write(2,p,n);(void)ignored;
    _exit(124);
}
static void stage(int id){phase=id;alarm(15);}
static int field(const char *buf,const char *name,char *dst,size_t cap){
    const char *p=strstr(buf,"\r\n");
    int found=0;
    size_t n=strlen(name);
    while(p){
        p+=2;
        const char *end=strstr(p,"\r\n");
        if(!end||p==end)break;
        if((size_t)(end-p)>n&&!strncasecmp(p,name,n)&&p[n]==':'){
            const char *v=p+n+1,*e=end;
            while(v<e&&(*v==' '||*v=='\t'))v++;
            while(e>v&&(e[-1]==' '||e[-1]=='\t'))e--;
            if(found||e<=v||(size_t)(e-v)>=cap)return 0;
            memcpy(dst,v,e-v);dst[e-v]=0;found=1;
        }
        p=end;
    }
    return found;
}
#ifndef HOST
#define HOST "vpn.example.org"
#endif
#include <openssl/evp.h>
#include <openssl/sha.h>
static void reject_http(const char *reason){
    char bad[]="HTTP/1.1 400 Bad Request\r\nConnection: close\r\nContent-Length: 0\r\n\r\n";
    fprintf(stderr,"[4.3] HTTP 400: %s\n",reason);
    exact(bad,sizeof bad-1,1);
    exit(1);
}
static int upgrade_token(char *str){
    char *save=NULL;
    for(char *t=strtok_r(str,", \t",&save);t;t=strtok_r(NULL,", \t",&save))
        if(!strcasecmp(t,"upgrade"))return 1;
    return 0;
}
static void handshake(void){
    char b[4096],key[64],val[300],msg[256],reply[512];
    unsigned char hash[20], accept[32];
    header(b);
    static const char uri[]="GET wss://" HOST "/ HTTP/1.1\r\n";
    static const char uriport[]="GET wss://" HOST ":443/ HTTP/1.1\r\n";
    int relative=!strncmp(b,"GET / HTTP/1.1\r\n",16);
    if(!relative && strncasecmp(b,uri,sizeof uri-1) && strncasecmp(b,uriport,sizeof uriport-1))
        reject_http("metodo o ruta");
    if(!field(b,"Host",val,sizeof val))reject_http("Host ausente o duplicado");
    if(!field(b,"Upgrade",val,sizeof val)||strcasecmp(val,"websocket"))reject_http("Upgrade");
    if(!field(b,"Connection",val,sizeof val)||!upgrade_token(val))reject_http("Connection");
    if(strcasestr(b,"\r\nTransfer-Encoding:") ||
        (strcasestr(b,"\r\nContent-Length:") && (!field(b,"Content-Length",val,sizeof val)||strcmp(val,"0"))))
        reject_http("cuerpo no permitido");
    int standard=strcasestr(b,"\r\nSec-WebSocket-Key:")!=NULL;
    if(standard){
        if(!field(b,"Sec-WebSocket-Key",key,sizeof key)||strlen(key)!=24)
            reject_http("Sec-WebSocket-Key");
    }else{
        /* El cliente Native original espera el Accept de la clave de ejemplo. */
        strcpy(key,"dGhlIHNhbXBsZSBub25jZQ==");
    }
    int len=snprintf(msg,sizeof msg,"%s258EAFA5-E914-47DA-95CA-C5AB0DC85B11",key);
    check(SHA1((unsigned char*)msg,len,hash)!=NULL,"WS");
    EVP_EncodeBlock(accept,hash,20);
    len=snprintf(reply,sizeof reply,"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n",accept);
    exact(reply,len,1);
    fprintf(stderr,"[4.3] HTTP 101 enviado, ruta=%s, clave_ws=%s, AUTH pendiente\n",
            relative?"relativa":"absoluta",standard?"presente":"perfil original");
}
static void authframe(int server,int tx,unsigned char *data){
    unsigned char buf[38]={0x82,32};
    int masked=server!=tx,h=masked?6:2;
    if(tx){
        if(masked){buf[1]|=128;check(RAND_bytes(buf+2,4)==1,"RNG");}
        for(int i=0;i<32;i++)buf[h+i]=data[i]^(masked?buf[2+i%4]:0);
        exact((char*)buf,h+32,1);
    }else{
        exact((char*)buf,2,0);
        if(buf[0]!=0x82||buf[1]!=(32+128*masked))stop("Trama AUTH invalida");
        exact((char*)buf+2,h+30,0);
        for(int i=0;i<32;i++)data[i]=buf[h+i]^(masked?buf[2+i%4]:0);
    }
}
static void authenticate(void){
    unsigned char key[32], input[65]={0}, mac[32],received[32];
    check(RAND_bytes(input+1,32)==1,"RNG");
    authframe(1,1,input+1);authframe(1,0,input+33);authframe(1,0,received);
    for(unsigned i=1;i<=32;i++){
        char name[64];snprintf(name,sizeof name,"keys/%u",i);
        FILE *f=fopen(name,"rb");if(!f)continue;
        int ok=fread(key,1,32,f)==32 && fgetc(f)==EOF;fclose(f);
        if(!ok)continue;
        check(HMAC(EVP_sha256(),key,32,input,65,mac,NULL)!=NULL,"HMAC");
        if(CRYPTO_memcmp(received,mac,32))continue;
        input[0]=1;
        check(HMAC(EVP_sha256(),key,32,input,65,mac,NULL)!=NULL,"HMAC");
        OPENSSL_cleanse(key,32);
        select_router(i);authframe(1,1,mac);return;
    }
    stop("AUTH rechazada");
}
static unsigned u16(const unsigned char *p) { return p[0] * 256u + p[1]; }
// IPv4 TCP/UDP all ports and ICMP. Both peers enforce the client address.
static int allowed(const unsigned char *p, unsigned n, int src_server) {
    if(n<21 || n>MTU || p[0]!=0x45 || u16(p+2)!=n)return 0;
    unsigned flags=u16(p+6), off=(flags&0x1fff)*8u, more=flags&0x2000;
    if((flags&0x8000) || ((off||more) && ((flags&0x4000)||p[9]!=17)))return 0;
    if((more && ((n-20)%8)) || off+n>65535 || (!off && n<28))return 0;
    const unsigned char *client=p+(src_server?16:12), *peer=p+(src_server?12:16);
    if(memcmp(client,client_ip,4))return 0;
    int local=!memcmp(peer,gateway,4);
    if(local && (gateway[2]!=1 || (p[9]!=6 && p[9]!=17)))
        return p[9]==1 && (p[20]==0||p[20]==8);
    unsigned a=peer[0],b=peer[1];
    if(!a || (a==10 && !local) || a==127 || a>=224 || (a==100 && b>=64 && b<128) ||
       (a==169 && b==254) || (a==172 && b>=16 && b<32) ||
       (a==192 && (b==168 || b==0)) || (a==198 && (b==18||b==19)))return 0;
    if(p[9]==1)return p[20]==(src_server?0:8) || (src_server && (p[20]==3 || p[20]==11 || p[20]==12));
    if(p[9]==17){
        if(off)return 1;
        unsigned len=u16(p+24);
        return more ? (len>n-20 && len<=65515) : len==n-20;
    }
    return p[9]==6 && n>=40 && (p[32]>>4)>=5 && 20u+4u*(p[32]>>4)<=n;
}
static int again(void) {
    return errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK;
}

static int transfer(int tx,unsigned char *p,int n,short *want){
    int r=tx?SSL_write(tls,p,n):SSL_read(tls,p,n);
    *want=tx?POLLOUT:POLLIN;
    if(r>0)return r;
    int e=SSL_get_error(tls,r);
    if(e==SSL_ERROR_WANT_READ)*want=POLLIN;
    else if(e==SSL_ERROR_WANT_WRITE)*want=POLLOUT;
    else {ERR_print_errors_fp(stderr);stop("Fin del canal TLS");}
    return 0;
}
static void mask(unsigned char *p,unsigned n,unsigned char *k){
    for(unsigned j=0;j<n;j++)p[j]^=k[j&3];
}
static void bridge(int s,int t,int server){
    unsigned char in[LIMIT],out[LIMIT],packet[MTU+1],keys[1024];
    unsigned used=0,end=0,k=sizeof keys;
    short rd=POLLIN,wr=POLLOUT;
    nonblock(s);nonblock(t);
    for(;;){
        unsigned pos=0;
        int blocked=0;
        while(used-pos>=2){
            unsigned char *p=in+pos;
            if(p[0]==0x88)return;
            if(p[0]!=0x82||(p[1]>>7)!=server)stop("Trama inesperada");
            unsigned n=p[1]&127,h=2;
            if(n==127)stop("Trama excesiva");
            if(n==126){if(used-pos<4)break;n=u16(p+2);h=4;if(n<126)stop("Longitud");}
            if(n>MTU||n<20)stop("MTU");
            if(server)h+=4;
            if(used-pos<h+n)break;
            if(server)mask(p+h,n,p+h-4);
            if(allowed(p+h,n,!server)){
                int r=write(t,p+h,n);
                if(r<0&&again()){
                    if(server)mask(p+h,n,p+h-4);
                    blocked=1;break;
                }
                if(r!=(int)n)fail("TUN write");
            }
            pos+=h+n;
        }
        if(pos){used-=pos;memmove(in,in+pos,used);}
        int pending=!blocked&&rd==POLLIN&&SSL_pending(tls)>0;
        struct pollfd f[2]={{s,(blocked?0:rd)|(end?wr:0),0},
            {t,(end?0:POLLIN)|(blocked?POLLOUT:0),0}};
        int ready=poll(f,2,pending?0:120000);
        if(ready<0){if(again())continue;fail("poll");}
        if(!pending&&!ready)return;
        if((f[0].revents|f[1].revents)&(POLLERR|POLLHUP|POLLNVAL))return;
        if(!blocked&&(pending||(f[0].revents&rd)))
            used+=transfer(0,in+used,LIMIT-used,&rd);
        int fresh=0;
        if(f[1].revents&POLLIN){
            for(int i=0;i<32&&end+MTU+8<=LIMIT;i++){
                int n=read(t,packet,sizeof packet);
                if(n<0&&again())break;
                if(n<=0)fail("TUN read");
                if(!allowed(packet,n,server))continue;
                out[end++]=0x82;
                out[end++]=(server?0:128)|(n<126?n:126);
                if(n>=126){out[end++]=n>>8;out[end++]=n&255;}
                if(!server){
                    if(k==sizeof keys){check(RAND_bytes(keys,sizeof keys)==1,"RNG");k=0;}
                    memcpy(out+end,keys+k,4);mask(packet,n,keys+k);k+=4;end+=4;
                }
                memcpy(out+end,packet,n);end+=n;fresh=1;
            }
        }
        if(end&&(fresh||(f[0].revents&wr))){
            int r=transfer(1,out,end,&wr);
            if(r>0){end-=r;memmove(out,out+r,end);}
        }
    }
}

int main(void){
    signal(SIGPIPE,SIG_IGN);signal(SIGALRM,timeout_handler);
    int s=0,one=1;
    setsockopt(s,IPPROTO_TCP,TCP_NODELAY,&one,sizeof one);
    stage(2);
    SSL_CTX *ctx=SSL_CTX_new(TLS_server_method());
    check(ctx&&SSL_CTX_set_min_proto_version(ctx,TLS1_3_VERSION)==1,"TLS");
    check(SSL_CTX_use_certificate_file(ctx,"server.crt",SSL_FILETYPE_PEM)==1 &&
          SSL_CTX_use_PrivateKey_file(ctx,"server.key",SSL_FILETYPE_PEM)==1 &&
          SSL_CTX_check_private_key(ctx)==1,"Certificado");
    tls=SSL_new(ctx);
    check(tls&&SSL_set_fd(tls,s)==1&&SSL_accept(tls)==1,"TLS");
    const char *name=SSL_get_servername(tls,TLSEXT_NAMETYPE_host_name);
    if(!name || strcasecmp(name,HOST))stop("SNI inválido");
    fprintf(stderr,"[4.3] TLS y SNI OK\n");
    stage(3);handshake();stage(4);authenticate();alarm(0);
    int t=device();
    fprintf(stderr,"ACTIVO router=%u interfaz=wnr%u cliente=%s TLS=%s\n",slot,slot,addr[0],SSL_get_cipher_name(tls));
    bridge(s,t,1);return 0;
}
