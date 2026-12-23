#define _GNU_SOURCE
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
static int device(int server) {
    struct ifreq r = {0};
    strcpy(r.ifr_name, "wstun0");
    int fd = open("/dev/net/tun", O_RDWR | O_CLOEXEC);
    if (fd < 0)
        fail("/dev/net/tun");
    r.ifr_flags = (short)(IFF_TUN | IFF_NO_PI | IFF_TUN_EXCL);
    if (ioctl(fd, TUNSETIFF, &r) < 0)
        fail("TUNSETIFF wstun0");
    int ctl = socket(AF_INET, SOCK_DGRAM, 0);
    if (ctl < 0)
        fail("socket");
    r.ifr_mtu = MTU;
    if (ioctl(ctl, SIOCSIFMTU, &r) < 0)
        fail("MTU");
    struct sockaddr_in ip = {.sin_family = AF_INET};
    ip.sin_addr.s_addr = inet_addr(addr[server]);
    memcpy(&r.ifr_addr, &ip, sizeof(ip));
    if (ioctl(ctl, SIOCSIFADDR, &r) < 0)
        fail("IP");
    ip.sin_addr.s_addr = inet_addr("255.255.255.252");
    memcpy(&r.ifr_netmask, &ip, sizeof(ip));
    if (ioctl(ctl, SIOCSIFNETMASK, &r) < 0)
        fail("netmask");
    if (ioctl(ctl, SIOCGIFFLAGS, &r) < 0)
        fail("flags");
    r.ifr_flags |= IFF_UP;
    if (ioctl(ctl, SIOCSIFFLAGS, &r) < 0)
        fail("UP");
    close(ctl);
    return fd;
}
#else
static int device(int server) {
    (void)server;
    return atoi(getenv("MOCK_FD"));
}
#endif


#include <openssl/ssl.h>
#include <openssl/err.h>
#include <openssl/rand.h>
#include <sys/wait.h>
static SSL *tls;
static int port;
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
typedef struct {
    char host[128];
    int port;
    char sni[128];
    char payload[2048];
    int backend_port;
} AppConfig;

static int extract_json_string(const char *json, const char *key, char *out, size_t max_len) {
    char search[128];
    snprintf(search, sizeof(search), "\"%s\"", key);
    const char *pos = strstr(json, search);
    if (!pos) return -1;
    pos = strchr(pos, ':');
    if (!pos) return -1;
    pos = strchr(pos, '"');
    if (!pos) return -1;
    pos++;
    const char *end = strchr(pos, '"');
    if (!end) return -1;
    size_t len = (size_t)(end - pos);
    if(len>=max_len)stop("Campo de absoluto.json demasiado largo");
    strncpy(out, pos, len);
    out[len] = '\0';
    return 0;
}

// Carga absoluto.json
int load_config(const char *filename, AppConfig *cfg) {
    FILE *f = fopen(filename, "rb");
    if (!f) return -1;

    fseek(f, 0, SEEK_END);
    long len = ftell(f);
    fseek(f, 0, SEEK_SET);

    if(len<1||len>65536){fclose(f); return -1;}
    char *data = (char *)malloc((size_t)len + 1);
    if(!data){fclose(f); return -1;}
    size_t read_bytes = fread(data, 1, (size_t)len, f);
    fclose(f);
    data[read_bytes] = '\0';

    cfg->port = 443;
    cfg->backend_port = 1799;
    cfg->host[0] = '\0';
    cfg->sni[0] = '\0';
    cfg->payload[0] = '\0';

    extract_json_string(data, "host", cfg->host, sizeof(cfg->host));
    extract_json_string(data, "sni", cfg->sni, sizeof(cfg->sni));
    extract_json_string(data, "payload", cfg->payload, sizeof(cfg->payload));

    const char *port_pos = strstr(data, "\"port\"");
    if (port_pos && (port_pos = strchr(port_pos, ':'))) cfg->port = atoi(port_pos + 1);

    const char *bport_pos = strstr(data, "\"backendPort\"");
    if (bport_pos && (bport_pos = strchr(bport_pos, ':'))) cfg->backend_port = atoi(bport_pos + 1);

    free(data);
    return (cfg->host[0] != '\0') ? 0 : -1;
}

static void unescape_string(char *src) {
    char *dst = src;
    while (*src) {
        if (*src == '\\' && *(src + 1) == 'r') { *dst++ = '\r'; src += 2; }
        else if (*src == '\\' && *(src + 1) == 'n') { *dst++ = '\n'; src += 2; }
        else if (*src == '\\' && *(src + 1) == 't') { *dst++ = '\t'; src += 2; }
        else { *dst++ = *src++; }
    }
    *dst = '\0';
}


static AppConfig profile;
static void readprofile(const char *file,const char *native,const char *entry,int report){
    if(load_config(file,&profile)!=0)stop("No se pudo leer host en absoluto.json");
    if(profile.port!=443&&profile.port!=8443)stop("Puerto de perfil incompatible");
    if(strspn(profile.host,"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz.-")!=strlen(profile.host)||profile.host[0]=='-')
        stop("host de perfil invalido");
    if(!profile.sni[0])stop("El perfil V1 no indica SNI. Requiere un nombre verificable.");
    char *p=profile.payload;
    if(*p)unescape_string(p);
    else snprintf(p,sizeof profile.payload,"GET / HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n",profile.sni);
    char name[512]={0},authority[300],uri[512];
    snprintf(authority,sizeof authority,"%s:%d",native,profile.port);
    int sni_ok=!strcasecmp(native,profile.sni);
    int tcp_ok=!strcasecmp(profile.host,entry);
    int host_ok=field(p,"Host",name,sizeof name)&&!strcasecmp(name,entry);
    snprintf(uri,sizeof uri,"GET wss://%s/",native);
    int uri_ok=!strncmp(p,"GET /",5)||!strncasecmp(p,uri,strlen(uri));
    snprintf(uri,sizeof uri,"GET wss://%s/",authority);
    uri_ok|=!strncasecmp(p,uri,strlen(uri));
    char *e=strstr(p,"\r\n\r\n");
    if(strcasecmp(entry,native)){
        char expected[1024];
        int len=snprintf(expected,sizeof expected,"GET wss://%s/ HTTP/1.1\r\nHost: %s\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n",native,entry);
        uri_ok=len>0&&(size_t)len<sizeof expected&&!strcmp(p,expected);
    }
    int shape=e&&!e[4]&&strstr(p," HTTP/1.1\r\n")&&field(p,"Upgrade",name,sizeof name)&&!strcasecmp(name,"websocket");
    if(report){
        printf("[V1] host TCP frente a HOST: %s\n",tcp_ok?"igual":"distinto");
        printf("[V1] puerto TCP: %d\n[V1] SNI: %s\n[V1] Host HTTP: %s\n[V1] Solicitud: %s\n[V1] Upgrade y CRLF: %s (%zu bytes)\n",profile.port,sni_ok?"coincide":"distinto",host_ok?"coincide":"distinto o ausente",uri_ok?"compatible":"revisar GET, Host, orden y CRLF",shape?"OK":"revisar",strlen(p));
        fflush(stdout);
    }
    if(!tcp_ok||!sni_ok||!host_ok||!uri_ok||!shape)stop("Revisa el JSON y conexion.conf. No se ha enviado nada.");
}

static int literal;
static int handle_ws_handshake_ssl(SSL *ssl, const char *client_ip) {
    char buf[4096];
    int bytes = SSL_read(ssl, buf, sizeof(buf) - 1);
    if (bytes <= 0) {
        fprintf(stderr, "[!] [%s] SSL_read falló en handshake\n", client_ip);
        return -1;
    }
    buf[bytes] = '\0';

    if (strstr(buf, "Upgrade:") == NULL && strstr(buf, "upgrade:") == NULL) {
        fprintf(stderr, "[!] [%s] No es petición WebSocket/Upgrade\n", client_ip);
        const char *bad = "HTTP/1.1 400 Bad Request\r\n\r\n";
        SSL_write(ssl, bad, strlen(bad));
        return -1;
    }

    fprintf(stderr,"[+] [%s] Petición HTTP recibida (%d bytes)\n", client_ip, bytes);

    const char *response =
        "HTTP/1.1 101 Switching Protocols\r\n"
        "Upgrade: websocket\r\n"
        "Connection: Upgrade\r\n"
        "Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n"
        "\r\n";

    if (SSL_write(ssl, response, strlen(response)) <= 0) {
        fprintf(stderr, "[!] [%s] SSL_write falló en handshake\n", client_ip);
        return -1;
    }

    fprintf(stderr,"[+] [%s] Handshake WebSocket (TLS) aceptado. Bridge activo.\n", client_ip);
    return 0;
}


static void upgrade(int server,const char *host,const char *path){
    if(server){
        if(handle_ws_handshake_ssl(tls,"compat-1.0")!=0)stop("Upgrade rechazado");
        fprintf(stderr,"[HTTP] 101 fijo enviado. Autenticacion pendiente\n");
        return;
    }
    (void)host;(void)path;
    char buf[4096],tmp[512];
    fprintf(stderr,"[HTTP] Enviando payload del perfil V1 (%zu bytes)\n",strlen(profile.payload));
    exact(profile.payload,strlen(profile.payload),1);
    header(buf);
    int status=0;
    if(sscanf(buf,"HTTP/1.1 %d",&status)!=1||status!=101){
        fprintf(stderr,"[HTTP] recibido %d, esperaba 101\n",status);exit(1);
    }
    if(!field(buf,"Upgrade",tmp,sizeof tmp)||strcasecmp(tmp,"websocket")||
       !field(buf,"Sec-WebSocket-Accept",tmp,sizeof tmp)||
       strcmp(tmp,"s3pPLMBiTxaQ9kYGzzhZRbK+xOo="))
        stop("101 incompatible con la respuesta fija de 1.0");
    fprintf(stderr,"[HTTP] 101 fijo verificado\n");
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
static void authenticate(int server){
    unsigned char secret[32],input[65],mac[32],received[32];
    FILE *f=fopen("secret","rb");
    check(f&&fread(secret,1,32,f)==32,"Falta secret");fclose(f);
    check(RAND_bytes(input+(server?1:33),32)==1,"RNG");
    authframe(server,server,input+1);
    authframe(server,!server,input+33);
    for(int side=0;side<=1;side++){
        input[0]=(unsigned char)side;
        check(HMAC(EVP_sha256(),secret,32,input,sizeof input,mac,NULL)!=NULL,"HMAC");
        if(server==side)authframe(server,1,mac);
        else{
            authframe(server,0,received);
            if(CRYPTO_memcmp(received,mac,32))stop("AUTH rechazada");
        }
    }
    fprintf(stderr,"[AUTH] OK\n");
}

static void trace_tls(const SSL *ssl,int where,int ret){
    if(where & SSL_CB_ALERT)
        fprintf(stderr,"[TLS] alerta %s %s\n",(where&SSL_CB_READ)?"recibida":"enviada",SSL_alert_desc_string_long(ret));
    else if(where & SSL_CB_LOOP)
        fprintf(stderr,"[TLS] %s\n",SSL_state_string_long(ssl));
}
static int connection(int server,const char *ip,const char *dev){
    int s=socket(AF_INET,SOCK_STREAM,0),one=1;
    if(s<0)fail("socket");
    struct sockaddr_in a={.sin_family=AF_INET,.sin_port=htons(port)};
    if(inet_pton(AF_INET,ip,&a.sin_addr)!=1)stop("IPv4 invalida");
    if(server){
        setsockopt(s,SOL_SOCKET,SO_REUSEADDR,&one,sizeof one);
        if(bind(s,(void*)&a,sizeof a)||listen(s,4))fail("bind/listen");
        fprintf(stderr,"Escuchando %s:%d TCP\n",ip,port);
        for(;;){
            int c=accept(s,NULL,NULL);
            if(c<0)fail("accept");
            pid_t pid=fork();
            if(pid<0)fail("fork");
            if(!pid){close(s);s=c;break;}
            close(c);
            while(waitpid(pid,NULL,0)<0&&errno==EINTR){}
        }
    }else{
        stage(1);
        if(setsockopt(s,IPPROTO_TCP,TCP_NODELAY,&one,sizeof one))fail("TCP_NODELAY");
        fprintf(stderr,"[TCP] destino %s:%d via %s\n",ip,port,dev);
        if(connect(s,(void*)&a,sizeof a)<0){perror("connect");close(s);return -1;}
        struct sockaddr_in local={0};
        socklen_t size=sizeof local;
        char src[INET_ADDRSTRLEN];
        if(getsockname(s,(void*)&local,&size)||!inet_ntop(AF_INET,&local.sin_addr,src,sizeof src))fail("getsockname");
        const char *expected=getenv("NATIVE_SOURCE");
        if(!expected||strcmp(src,expected))stop("IP local inesperada, se cancela antes de enviar TLS");
        fprintf(stderr,"[TCP] conectado por %s desde %s\n",dev,src);
    }
    if(setsockopt(s,IPPROTO_TCP,TCP_NODELAY,&one,sizeof one))fail("NODELAY");
    return s;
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
        if(poll(f,2,pending?0:-1)<0){if(again())continue;fail("poll");}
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
                    memcpy(out+end,keys+k,4); end+=4;
                    unsigned j=0;
                    uint32_t key,word;
                    memcpy(&key,keys+k,4);
                    for(;j+4<=(unsigned)n;j+=4){
                        memcpy(&word,packet+j,4); word^=key;
                        memcpy(out+end+j,&word,4);
                    }
                    for(;j<(unsigned)n;j++)out[end+j]=packet[j]^keys[k+(j&3)];
                    k+=4;
                }
                if(server)memcpy(out+end,packet,n);
                end+=n;fresh=1;
            }
        }
        if(end&&(fresh||(f[0].revents&wr))){
            int r=transfer(1,out,end,&wr);
            if(r>0){end-=r;memmove(out,out+r,end);}
        }
    }
}

int main(int argc,char **argv){
    if(argc==2 && !strcmp(argv[1],"diagnostico")){
        unsigned char tmp[16];
        printf("[B310] ARMv7-A / %s\n",OpenSSL_version(OPENSSL_VERSION));
        check(RAND_bytes(tmp,sizeof tmp)==1,"RNG");
        puts("[B310] RNG OK");
        struct ifreq r={0};
        strcpy(r.ifr_name,"wnprobe%d");
        r.ifr_flags=IFF_TUN|IFF_NO_PI|IFF_TUN_EXCL;
        int t=open("/dev/net/tun",O_RDWR|O_CLOEXEC);
        if(t<0)fail("/dev/net/tun");
        if(ioctl(t,TUNSETIFF,&r)<0)fail("TUNSETIFF");
        close(t);
        puts("[B310] TUN temporal OK");
        return 0;
    }
    if(argc==5&&(!strcmp(argv[1],"comparar")||!strcmp(argv[1],"destino"))){
        readprofile(argv[2],argv[3],argv[4],!strcmp(argv[1],"comparar"));
        if(!strcmp(argv[1],"destino"))printf("%s %d\n",profile.host,profile.port);
        return 0;
    }
    const char *id=getenv("WN_ID");
    if(!id||atoi(id)<1||atoi(id)>32)stop("Falta WN_ID 1..32");
    select_router(atoi(id));
    if(argc!=9)stop("server|client IP_o_DEV puerto CA dominio URI Host modo");
    const char *host=argv[5];
    literal=0;
    if(argv[6][0]!='/')stop("Se requiere ruta relativa");
    if(!literal&&strcmp(argv[8],"ws"))stop("Modo invalido");
    for(int i=5;i<=7;i++){
        if(!argv[i][0]||strlen(argv[i])>(i==6?1000:253))stop("Longitud invalida");
        for(unsigned char *p=(unsigned char*)argv[i];*p;p++)
            if(*p<=32||*p>=127)stop("Caracter invalido");
    }
    int server=!strcmp(argv[1],"server");
#ifndef MOCK
    if(server)stop("Este paquete solo incluye el cliente Native 4.3");
#endif
    if(!server&&strcmp(argv[1],"client"))stop("Rol incorrecto");
    port=atoi(argv[3]);
    if(port!=443&&port!=8443)stop("Puerto incorrecto");
    if(!server){
        const char *file=getenv("NATIVE_JSON");
        if(!file)stop("Falta perfil");
        readprofile(file,host,argv[7],0);
        if(profile.port!=port)stop("Puerto del perfil distinto");
        host=profile.sni;
    }
    signal(SIGPIPE,SIG_IGN);signal(SIGALRM,timeout_handler);
    SSL_CTX *ctx=SSL_CTX_new(server?TLS_server_method():TLS_client_method());
    check(ctx&&SSL_CTX_set_min_proto_version(ctx,TLS1_2_VERSION)==1,"TLS");
    int s=-1;
    if(server){
        check(SSL_CTX_use_certificate_file(ctx,"local.crt",SSL_FILETYPE_PEM)==1 &&
              SSL_CTX_use_PrivateKey_file(ctx,"local.key",SSL_FILETYPE_PEM)==1 &&
              SSL_CTX_check_private_key(ctx)==1,"Certificados");
        s=connection(1,argv[2],NULL);
    }else{
        SSL_CTX_set_verify(ctx,SSL_VERIFY_PEER,NULL);
        check(SSL_CTX_load_verify_locations(ctx,argv[4],NULL)==1,"Falta ca-bundle");
        const char *target=getenv("WSTUN_WAN_IP");
        if(!target||!*target)stop("Falta IPv4 WAN");
        if(getenv("NATIVE_TRACE"))SSL_CTX_set_info_callback(ctx,trace_tls);
        if(!getenv("NATIVE_AUTO_TLS"))
            check(SSL_CTX_set_ciphersuites(ctx,"TLS_CHACHA20_POLY1305_SHA256:TLS_AES_128_GCM_SHA256:TLS_AES_256_GCM_SHA384")==1,"TLS 1.3");
        s=connection(0,target,argv[2]);
        if(s<0)return 70;
    }
    stage(2);
    tls=SSL_new(ctx);
    check(tls&&SSL_set_fd(tls,s)==1,"SSL");
    if(!server)check(SSL_set_tlsext_host_name(tls,host)==1&&SSL_set1_host(tls,host)==1,"SNI");
    if(!server)fprintf(stderr,"[TLS] SNI y certificado: %s\n",host);
    if((server?SSL_accept(tls):SSL_connect(tls))!=1){
        ERR_print_errors_fp(stderr);fprintf(stderr,"[TLS] fallo de negociacion\n");return 71;
    }
    fprintf(stderr,"[TLS] %s\n",SSL_get_cipher_name(tls));
    stage(3);upgrade(server,argv[7],argv[6]);stage(4);authenticate(server);alarm(0);
    int t=device(server);
    fprintf(stderr,"ACTIVO wstun0 %s/30 MTU %d\n",addr[server],MTU);
    bridge(s,t,server);
    return 0;
}
